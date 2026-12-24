using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Hrms.Application;
using Hrms.Application.Features;
using Microsoft.AspNetCore.DataProtection;
using OtpNet;

namespace Hrms.Api.Security;

public sealed record Challenge(string Ticket, string? SetupKey);
public sealed record FactorRequest(string Ticket, string Code);

public sealed class AuthenticatorFlow(Authentication auth, ISessions sessions, IDataKeys keys,
    IDataProtectionProvider provider, TimeProvider clock)
{
    private readonly ITimeLimitedDataProtector protector = provider.CreateProtector("HRMS.login.v1").ToTimeLimitedDataProtector();
    private sealed record Ticket(int UserId, string PasswordStamp, Guid Family, string? SetupKey);
    private static byte[] Digest(string value) => SHA256.HashData(Encoding.UTF8.GetBytes(value));

    public async Task<Challenge> Begin(LoginRequest request, CancellationToken ct)
    {
        var user = await auth.VerifyPassword(request, ct);
        var factor = await sessions.Factor(user.UserId, ct);
        string? setup = factor == null ? Base32Encoding.ToString(RandomNumberGenerator.GetBytes(20)) : null;
        var ticket = new Ticket(user.UserId, Convert.ToHexString(Digest(user.PasswordHash)), Guid.NewGuid(), setup);
        return new(protector.Protect(JsonSerializer.Serialize(ticket), TimeSpan.FromMinutes(5)), setup);
    }

    public async Task<(SignIn Login, string[]? Codes)> Complete(FactorRequest request, CancellationToken ct)
    {
        if (request.Ticket is not { Length: > 0 and < 2048 } || request.Code is not { Length: 6 or 32 })
            throw new RequestFailure(400);
        Ticket ticket;
        try { ticket = JsonSerializer.Deserialize<Ticket>(protector.Unprotect(request.Ticket))!; }
        catch (CryptographicException) { throw new RequestFailure(401); }
        var user = await sessions.Credentials(null, ticket.UserId, ct);
        if (user == null || Convert.ToHexString(Digest(user.PasswordHash)) != ticket.PasswordStamp)
            throw new RequestFailure(401);
        var factor = await sessions.Factor(user.UserId, ct);
        if ((factor == null) != (ticket.SetupKey != null)) throw new RequestFailure(401);
        using var key = await keys.Resolve(factor?.KeyVersion, ct);
        var secret = factor == null ? Base32Encoding.ToBytes(ticket.SetupKey!) :
            Envelope.Open(key, user.UserId, "authenticator", factor.SecretEnvelope);
        try
        {
            long? step = null;
            if (request.Code.Length == 6 && request.Code.All(char.IsAsciiDigit) &&
                new Totp(secret).VerifyTotp(clock.GetUtcNow().UtcDateTime, request.Code, out long matched,
                    VerificationWindow.RfcSpecifiedNetworkDelay)) step = matched;
            byte[]? recovery = factor != null && request.Code.Length == 32 && request.Code.All(char.IsAsciiHexDigit)
                ? Digest(request.Code.ToUpperInvariant()) : null;
            string[]? codes = null;
            Authenticator? enrollment = null;
            if (factor == null && step.HasValue)
            {
                codes = Enumerable.Range(0, 10).Select(_ => Convert.ToHexString(RandomNumberGenerator.GetBytes(16))).ToArray();
                enrollment = new(Envelope.Seal(key, user.UserId, "authenticator", secret), key.Version);
            }
            var login = await auth.Finish(user, ticket.Family, step, recovery, enrollment,
                codes?.Select(c => Convert.ToHexString(Digest(c))).ToArray(), ct);
            return (login, codes);
        }
        finally { CryptographicOperations.ZeroMemory(secret); }
    }
}
