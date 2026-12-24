using System.Security.Cryptography;
using System.Text;

namespace Hrms.Application;

public sealed class Authentication(ISessions sessions, IPasswords passwords, IResetEmail email, TimeProvider clock, IPasswordScreen screen)
{
    public static readonly TimeSpan RefreshLifetime = TimeSpan.FromDays(7);
    public static readonly TimeSpan AccessLifetime = TimeSpan.FromMinutes(15);
    private static string Token() => Convert.ToHexString(RandomNumberGenerator.GetBytes(32));
    private static byte[] Digest(string token) => SHA256.HashData(Encoding.ASCII.GetBytes(token));
    private static bool Valid(string? token) => token is { Length: 64 } && token.All(char.IsAsciiHexDigit);
    private DateTime Expires => clock.GetUtcNow().UtcDateTime + RefreshLifetime;

    public async Task<Credentials> VerifyPassword(LoginRequest request, CancellationToken ct)
    {
        if (!AccountValidator.ValidEmail(request.Email) || request.Password is not { Length: > 0 and <= 128 })
            throw new RequestFailure(400);
        var user = await sessions.Credentials(request.Email, null, ct);
        if (user is null)
        {
            // Match the password derivation cost for locked, unknown and disabled users.
            passwords.Hash(request.Password);
            throw new RequestFailure(401);
        }
        if (passwords.Verify(user.PasswordHash, request.Password)) return user;
        await sessions.Login(user, false, Digest(Token()), Guid.NewGuid(), Expires, ct);
        throw new RequestFailure(401);
    }

    public async Task<SignIn> Finish(Credentials user, Guid family, long? step, byte[]? recovery,
        Authenticator? enrollment, string[]? codes, CancellationToken ct)
    {
        var token = Token();
        if (!await sessions.Finish(user, family, Digest(token), Expires, step, recovery, enrollment, codes, ct))
            throw new RequestFailure(401);
        var session = await sessions.Get(user.UserId, family, null, ct);
        return new SignIn(session ?? throw new RequestFailure(401), token);
    }

    public async Task<SignIn> Refresh(string? previous, CancellationToken ct)
    {
        if (!Valid(previous)) throw new RequestFailure(401);
        var next = Token();
        var hash = Digest(next);
        var id = await sessions.Rotate(Digest(previous!), hash, Expires, ct) ?? throw new RequestFailure(401);
        var session = await sessions.Get(id, null, hash, ct);
        return new SignIn(session ?? throw new RequestFailure(401), next);
    }

    public Task Logout(string? token, CancellationToken ct) =>
        Valid(token) ? sessions.Revoke(Digest(token!), ct) : Task.CompletedTask;

    public async Task Forgot(string address, CancellationToken ct)
    {
        if (!AccountValidator.ValidEmail(address)) throw new RequestFailure(400);
        var token = Token();
        var recipient = await sessions.RequestReset(address, Digest(token), ct);
        if (recipient is not null) await email.Send(recipient, token, ct);
    }

    public Task Reset(ResetRequest request, CancellationToken ct)
    {
        if (!Valid(request.Token) || !AccountValidator.ValidPassword(request.NewPassword))
            throw new RequestFailure(400);
        screen.Check(request.NewPassword);
        return sessions.SetPassword(passwords.Hash(request.NewPassword), null, Digest(request.Token), ct);
    }

    public async Task Change(int actor, ChangeRequest request, CancellationToken ct)
    {
        if (request.CurrentPassword is not { Length: > 0 and <= 128 } ||
            !AccountValidator.ValidPassword(request.NewPassword)) throw new RequestFailure(400);
        var current = await sessions.Credentials(null, actor, ct);
        if (current is null || !passwords.Verify(current.PasswordHash, request.CurrentPassword))
            throw new RequestFailure(400);
        screen.Check(request.NewPassword);
        await sessions.SetPassword(passwords.Hash(request.NewPassword), current, null, ct);
    }

    public Task Bootstrap(string address, string password, CancellationToken ct)
    {
        if (!AccountValidator.ValidEmail(address) || !AccountValidator.ValidPassword(password))
            throw new RequestFailure(400);
        screen.Check(password);
        return sessions.Bootstrap(address, passwords.Hash(password), ct);
    }
}
