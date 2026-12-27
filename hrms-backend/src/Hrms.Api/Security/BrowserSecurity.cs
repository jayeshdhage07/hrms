using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using System.Net;

namespace Hrms.Api.Security;

// Require a recent full password + second factor login on privileged mutations.
[AttributeUsage(AttributeTargets.Class | AttributeTargets.Method)]
public sealed class RecentAuthenticationAttribute : Attribute, IAuthorizationFilter
{
    public void OnAuthorization(AuthorizationFilterContext context)
    {
        var http = context.HttpContext;
        if (HttpMethods.IsGet(http.Request.Method) || HttpMethods.IsHead(http.Request.Method)) return;
        var user = http.RequestServices.GetRequiredService<CurrentUser>();
        var clock = http.RequestServices.GetRequiredService<TimeProvider>();
        if (user.VerifiedAtUtc >= clock.GetUtcNow().UtcDateTime.AddMinutes(-15)) return;
        http.Response.Headers["X-Hrms-Reauthenticate"] = "required";
        context.Result = new StatusCodeResult(StatusCodes.Status403Forbidden);
    }
}

public static class BrowserSecurity
{
    public static void Configure(WebApplicationBuilder builder)
    {
        builder.Services.Configure<ForwardedHeadersOptions>(options =>
        {
            options.KnownProxies.Clear();
            options.KnownIPNetworks.Clear();
            foreach (var item in builder.Configuration.GetSection("TrustedProxies").GetChildren())
                options.KnownProxies.Add(IPAddress.Parse(item.Value!));
            if (options.KnownProxies.Count > 0)
            {
                options.ForwardLimit = 1;
                options.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
            }
        });
    }

    public static async Task Headers(HttpContext http, RequestDelegate next)
    {
        http.Response.OnStarting(() =>
        {
            var headers = http.Response.Headers;
            headers.CacheControl = "no-store";
            headers.XContentTypeOptions = "nosniff";
            headers.XFrameOptions = "DENY";
            headers.ContentSecurityPolicy = "default-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'";
            headers["Referrer-Policy"] = "no-referrer";
            headers["Permissions-Policy"] = "camera=(), microphone=(), geolocation=(), payment=()";
            return Task.CompletedTask;
        });
        await next(http);
    }
}
