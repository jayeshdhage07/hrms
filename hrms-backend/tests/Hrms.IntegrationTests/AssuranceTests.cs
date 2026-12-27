using System.Net;
using System.Net.Http.Json;
using System.Data;
using Dapper;
using Hrms.Api.Security;
using OtpNet;

namespace Hrms.IntegrationTests;

public sealed partial class AuthenticationTests
{
    private async Task<Challenge> BeginFactor()
    {
        var first = await Post("login", new { email = Admin, password });
        Assert.Equal(HttpStatusCode.Accepted, first.StatusCode);
        return (await first.Content.ReadFromJsonAsync<Challenge>())!;
    }

    [Fact]
    public async Task Second_factor_is_required_and_recovery_codes_are_consumed_once()
    {
        var setup = await BeginFactor();
        Assert.NotNull(setup.SetupKey);
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/v1/auth/me")).StatusCode);
        var totp = new Totp(Base32Encoding.ToBytes(setup.SetupKey));
        var code = totp.ComputeTotp();
        var response = await Post("verify", new FactorRequest(setup.Ticket, code));
        response.EnsureSuccessStatusCode();
        var result = await response.Content.ReadFromJsonAsync<System.Text.Json.JsonElement>();
        var codes = result.GetProperty("recoveryCodes");
        Assert.Equal(10, codes.GetArrayLength());
        var next = await BeginFactor();
        Assert.Null(next.SetupKey);
        Assert.Equal(HttpStatusCode.Unauthorized, (await Post("verify", new FactorRequest(next.Ticket, code))).StatusCode);
        var backup = codes[0].GetString()!;
        Assert.Equal(HttpStatusCode.OK, (await Post("verify", new FactorRequest(next.Ticket, backup))).StatusCode);
        var retry = await BeginFactor();
        Assert.Equal(HttpStatusCode.Unauthorized, (await Post("verify", new FactorRequest(retry.Ticket, backup))).StatusCode);
    }

    [Fact]
    public async Task Session_age_limits_privileged_writes_then_blocks_bearer_and_refresh()
    {
        var cookie = await SignIn();
        async Task Age(int days) => await db.ExecuteAsync("#AccountFixture", new { Email = Admin, AgeDays = days },
            transaction, commandType: CommandType.StoredProcedure);
        await Age(1);
        var response = await client.PostAsJsonAsync("/api/v1/roles", new { name = "Trial" });
        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
        Assert.True(response.Headers.Contains("X-Hrms-Reauthenticate"));
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync("/api/v1/auth/me")).StatusCode);
        await Age(15);
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/v1/auth/me")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await WithCookie("refresh", cookie)).StatusCode);
    }

    [Fact]
    public async Task Browser_headers_and_password_screen_are_enforced()
    {
        var response = await client.GetAsync("/api/v1/auth/me");
        foreach (var name in new[] { "Content-Security-Policy", "Permissions-Policy", "X-Frame-Options",
            "X-Content-Type-Options", "Referrer-Policy", "Cache-Control" }) Assert.True(response.Headers.Contains(name));
        Assert.False(response.Headers.Contains("Access-Control-Allow-Origin"));
        await SignIn();
        var create = await client.PostAsJsonAsync("/api/v1/users", new { email = Other, password = new string('a', 20) });
        Assert.Equal(HttpStatusCode.UnprocessableEntity, create.StatusCode);
    }

    [Theory]
    [InlineData("Privacy.Manage", "Own")]
    [InlineData("Privacy.Manage", "Team")]
    [InlineData("Org.Read", "Own")]
    [InlineData("Org.Manage", "Team")]
    public async Task All_only_permissions_reject_narrower_scopes_at_api_and_sql(string code, string dataScope)
    {
        await SignIn();
        var roleId = await Create("roles", new { name = $"Scope-{Guid.NewGuid():N}" });
        var rolePath = $"/api/v1/roles/{roleId}";
        var role = await client.GetFromJsonAsync<Hrms.Domain.Role>(rolePath);
        var api = await client.PutAsJsonAsync(rolePath + "/permissions",
            new { role!.RowVer, grants = new[] { new Hrms.Domain.Grant(code, dataScope) } });
        Assert.Equal(HttpStatusCode.BadRequest, api.StatusCode);
        var error = await Assert.ThrowsAsync<Microsoft.Data.SqlClient.SqlException>(() =>
            db.ExecuteAsync("auth.usp_Role_SetPermissions", new
            {
                ActorUserId = adminId, Id = roleId, role.RowVer,
                Grants = System.Text.Json.JsonSerializer.Serialize(new[] { new { Code = code, DataScope = dataScope } })
            }, transaction, commandType: CommandType.StoredProcedure));
        Assert.Equal(50409, error.Number);
    }

    [Fact]
    public async Task Authenticated_privacy_mutations_are_rate_limited_with_retry_after()
    {
        await SignIn();
        for (var i = 0; i < 20; i++)
            Assert.Equal(HttpStatusCode.BadRequest,
                (await client.PostAsJsonAsync("/api/v1/privacy/requests", new { kind = "Invalid" })).StatusCode);
        var limited = await client.PostAsJsonAsync("/api/v1/privacy/requests", new { kind = "Invalid" });
        Assert.Equal(HttpStatusCode.TooManyRequests, limited.StatusCode);
        Assert.Equal("60", limited.Headers.RetryAfter?.Delta?.TotalSeconds.ToString());
    }
}
