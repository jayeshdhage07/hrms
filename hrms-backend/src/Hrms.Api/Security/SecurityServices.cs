using System.Globalization;
using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Threading.RateLimiting;
using Hrms.Application;
using Hrms.Domain;
using Hrms.Infrastructure.Persistence;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.Data.SqlClient;
using Microsoft.IdentityModel.Tokens;

namespace Hrms.Api.Security;

public sealed class Passwords : IPasswords
{
    private readonly PasswordHasher<Passwords> hasher = new();
    public string Hash(string password) => hasher.HashPassword(this, password);
    public bool Verify(string hash, string password) =>
        hasher.VerifyHashedPassword(this, hash, password) != PasswordVerificationResult.Failed;
}

public sealed class Tokens(SymmetricSecurityKey key, TimeProvider clock)
{
    public const string Issuer = "hrms-api";
    public const string Audience = "hrms-web";

    public string Issue(Session session)
    {
        var now = clock.GetUtcNow().UtcDateTime;
        var token = new JwtSecurityToken(Issuer, Audience,
            [new Claim("sub", session.Profile.UserId.ToString(CultureInfo.InvariantCulture)),
             new Claim("sid", session.FamilyId.ToString()), new Claim("jti", Guid.NewGuid().ToString())],
            now, now + Authentication.AccessLifetime, new SigningCredentials(key, SecurityAlgorithms.HmacSha256));
        return new JwtSecurityTokenHandler().WriteToken(token);
    }
}

public sealed class CurrentUser
{
    public DateTime VerifiedAtUtc { get; set; }
    public Profile? Profile { get; set; }
    public int Id => Profile?.UserId ?? throw new RequestFailure(401);
}

public static class SecurityServices
{
    public static void AddHrmsSecurity(this WebApplicationBuilder builder)
    {
        var services = builder.Services;
        var config = builder.Configuration;
        var secret = config["Auth:SigningKey"];
        var bytes = string.IsNullOrWhiteSpace(secret) && builder.Environment.IsDevelopment()
            ? RandomNumberGenerator.GetBytes(32)
            : Convert.FromBase64String(secret ?? "");
        if (bytes.Length < 32) throw new InvalidOperationException("Configure a 256-bit Auth signing key.");
        var key = new SymmetricSecurityKey(bytes);
        services.AddSingleton(key);
        services.AddSingleton(TimeProvider.System);
        services.AddSingleton<Tokens>();
        services.AddSingleton<IPasswords, Passwords>();
        services.AddScoped<CurrentUser>();
        services.AddDataProtection();
        services.AddSingleton<IPasswordScreen, PasswordScreen>();
        services.AddScoped<AuthenticatorFlow>();
        services.AddScoped<Authentication>();
        services.AddScoped(_ => new SqlConnection(config.GetConnectionString("Hrms")
            ?? throw new InvalidOperationException("Missing HRMS connection.")));
        services.AddScoped<SqlStore>();
        services.AddScoped<IPrivacy>(sp => sp.GetRequiredService<SqlStore>());
        services.AddScoped<ISessions>(sp => sp.GetRequiredService<SqlStore>());
        services.AddScoped<IAccess>(sp => sp.GetRequiredService<SqlStore>());
        services.AddSingleton<AccountValidator>();
        services.AddSingleton<GrantValidator>();
        services.AddSingleton<ResetMail>();
        services.AddSingleton<IResetEmail>(sp => sp.GetRequiredService<ResetMail>());
        if (!CloudServices.Staging(config)) services.AddHostedService<ResetMailWorker>();

        services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer(options =>
        {
            options.IncludeErrorDetails = false;
            options.MapInboundClaims = false;
            options.SaveToken = false;
            options.TokenValidationParameters = new()
            {
                ValidIssuer = Tokens.Issuer, ValidAudience = Tokens.Audience, IssuerSigningKey = key,
                ValidateIssuerSigningKey = true, ValidateIssuer = true, ValidateAudience = true,
                ValidateLifetime = true, ClockSkew = TimeSpan.Zero, ValidAlgorithms = [SecurityAlgorithms.HmacSha256]
            };
            options.Events = new JwtBearerEvents { OnTokenValidated = LoadSession };
        });
        services.AddAuthorization(options =>
        {
            options.FallbackPolicy = new Microsoft.AspNetCore.Authorization.AuthorizationPolicyBuilder()
                .RequireAuthenticatedUser().Build();
            foreach (var permission in new[] { Permissions.Users, Permissions.Roles, "Privacy.Manage" })
                options.AddPolicy(permission, p => p.RequireAuthenticatedUser().RequireClaim("manage", permission));
            foreach (var permission in new[] { WorkforcePermissions.Directory, WorkforcePermissions.OrgRead,
                WorkforcePermissions.OrgManage, WorkforcePermissions.EmployeeWrite, "Employee.Create",
                WorkforcePermissions.HistoryRead, WorkforcePermissions.IdentityRead, WorkforcePermissions.IdentityManage,
                WorkforcePermissions.DocumentRead, WorkforcePermissions.DocumentManage,
                "Exit.Read", "Exit.Manage", "Exit.Clear", "Exit.Request", "Report.Workforce", "Report.Time", "Report.Export", "Settlement.Read", "Settlement.Publish", "Audit.Read",
                "Holiday.Read", "Holiday.Manage", "Attendance.Read", "Attendance.Approve", "Attendance.Manage", "Attendance.Request", "Attendance.Punch", "Leave.Read", "Leave.Manage", "Leave.Approve", "Leave.Calendar", "Leave.Apply",
                "Payroll.Configure", "Salary.Manage", "Tax.Read", "Tax.Review", "Payroll.Read", "Payroll.Export", "Payslip.Publish", "Payslip.Read", "Report.Payroll", "Tax.Submit", "Payroll.Prepare", "Payroll.Approve" })
                options.AddPolicy(permission, p => p.RequireAuthenticatedUser().RequireClaim("permission", permission));
        });
        services.AddRateLimiter(options =>
        {
            options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
            options.OnRejected = (context, _) =>
            {
                context.HttpContext.Response.Headers.RetryAfter = "60";
                return ValueTask.CompletedTask;
            };
            static string IpKey(HttpContext context) => context.Connection.RemoteIpAddress?.ToString() ?? "local";
            static string UserOrIpKey(HttpContext context)
            {
                var current = context.RequestServices.GetService<CurrentUser>()?.Profile?.UserId;
                if (current is int id) return $"u:{id}";
                var sub = context.User.FindFirst("sub")?.Value;
                return sub is { Length: > 0 } ? $"u:{sub}" : $"ip:{IpKey(context)}";
            }
            static RateLimitPartition<string> Window(string key, int limit) =>
                RateLimitPartition.GetFixedWindowLimiter(key, _ => new FixedWindowRateLimiterOptions
                {
                    PermitLimit = limit, Window = TimeSpan.FromMinutes(1), QueueLimit = 0
                });
            options.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(context =>
            {
                if (context.Request.Path.Equals("/api/v1/health", StringComparison.OrdinalIgnoreCase))
                    return RateLimitPartition.GetNoLimiter("health");
                var current = context.RequestServices.GetService<CurrentUser>()?.Profile?.UserId;
                if (current is int id) return Window($"g:u:{id}", 300);
                var sub = context.User.FindFirst("sub")?.Value;
                if (sub is { Length: > 0 }) return Window($"g:u:{sub}", 300);
                return Window($"g:ip:{IpKey(context)}", 120);
            });
            options.AddPolicy("auth", context =>
            {
                var action = context.GetEndpoint()?.Metadata.GetMetadata<Microsoft.AspNetCore.Mvc.Controllers.ControllerActionDescriptor>()?.ActionName;
                return RateLimitPartition.GetFixedWindowLimiter((context.Connection.RemoteIpAddress, action),
                    _ => new FixedWindowRateLimiterOptions
                    {
                        PermitLimit = action switch { "Forgot" => 5, "Refresh" => 60, _ => 15 },
                        Window = TimeSpan.FromMinutes(1), QueueLimit = 0
                    });
            });
            options.AddPolicy("ready", context => Window($"r:{IpKey(context)}", 20));
            options.AddPolicy("export", context => Window($"e:{UserOrIpKey(context)}", 20));
            options.AddPolicy("upload", context => Window($"up:{UserOrIpKey(context)}", 10));
            options.AddPolicy("privacy", context => Window($"p:{UserOrIpKey(context)}", 20));
        });
    }

    private static async Task LoadSession(TokenValidatedContext context)
    {
        var principal = context.Principal!;
        if (!int.TryParse(principal.FindFirstValue("sub"), out var id)
            || !Guid.TryParse(principal.FindFirstValue("sid"), out var family))
        {
            context.Fail("Invalid session.");
            return;
        }
        var services = context.HttpContext.RequestServices;
        var session = await services.GetRequiredService<ISessions>().Get(id, family, null, context.HttpContext.RequestAborted);
        if (session is null)
        {
            context.Fail("Inactive session.");
            return;
        }
        services.GetRequiredService<CurrentUser>().VerifiedAtUtc = session.VerifiedAtUtc;
        services.GetRequiredService<CurrentUser>().Profile = session.Profile;
        foreach (var code in WorkforcePermissions.Policies(session.Profile).Distinct())
            ((ClaimsIdentity)principal.Identity!).AddClaim(new Claim("permission", code));
        foreach (var code in new[] { Permissions.Users, Permissions.Roles, "Privacy.Manage" })
            if (session.Profile.CanManage(code))
                ((ClaimsIdentity)principal.Identity!).AddClaim(new Claim("manage", code));
    }
}
