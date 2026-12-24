using Hrms.Api.Security;
using Hrms.Application;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace Hrms.Api.Controllers;

[ApiController, Route("api/v1/auth"), EnableRateLimiting("auth")]
public sealed class AuthController(Authentication auth, AuthenticatorFlow flow, Tokens tokens, CurrentUser current) : ControllerBase
{
    private const string Cookie = "__Secure-hrms-refresh";
    private static CookieOptions Options => new()
    {
        HttpOnly = true, Secure = true, SameSite = SameSiteMode.Strict,
        Path = "/api/v1/auth", MaxAge = Authentication.RefreshLifetime
    };

    private IActionResult SignedIn(SignIn signIn, string[]? recoveryCodes = null)
    {
        var jwt = tokens.Issue(signIn.Session);
        Response.Cookies.Append(Cookie, signIn.RefreshToken, Options);
        return Ok(new { AccessToken = jwt, signIn.Session.Profile, recoveryCodes });
    }

    [AllowAnonymous, CookieOrigin, HttpPost("login")]
    public async Task<IActionResult> Login(LoginRequest request, CancellationToken ct)
        => Accepted(await flow.Begin(request, ct));

    [AllowAnonymous, CookieOrigin, HttpPost("verify")]
    public async Task<IActionResult> Verify(FactorRequest request, CancellationToken ct)
    {
        var (login, codes) = await flow.Complete(request, ct);
        await auth.Logout(Request.Cookies[Cookie], ct);
        return SignedIn(login, codes);
    }

    [AllowAnonymous, CookieOrigin, HttpPost("refresh")]
    public async Task<IActionResult> Refresh(CancellationToken ct) =>
        SignedIn(await auth.Refresh(Request.Cookies[Cookie], ct));

    [AllowAnonymous, CookieOrigin, HttpPost("logout")]
    public async Task<IActionResult> Logout(CancellationToken ct)
    {
        await auth.Logout(Request.Cookies[Cookie], ct);
        Response.Cookies.Delete(Cookie, Options);
        return NoContent();
    }

    [HttpGet("me")]
    public IActionResult Me() => Ok(current.Profile);

    [CookieOrigin, HttpPost("change-password")]
    public async Task<IActionResult> Change(ChangeRequest request, CancellationToken ct)
    {
        await auth.Change(current.Id, request, ct);
        Response.Cookies.Delete(Cookie, Options);
        return NoContent();
    }

    [AllowAnonymous, HttpPost("forgot-password")]
    public async Task<IActionResult> Forgot(ForgotRequest request, CancellationToken ct)
    {
        await auth.Forgot(request.Email, ct);
        return Accepted();
    }

    [AllowAnonymous, HttpPost("reset-password")]
    public async Task<IActionResult> Reset(ResetRequest request, CancellationToken ct)
    {
        await auth.Reset(request, ct);
        return NoContent();
    }
}
