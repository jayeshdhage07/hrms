using System.Net;
using OtpNet;
using System.Data;
using Dapper;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Domain;
using Hrms.Infrastructure.Persistence;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.DependencyInjection;

namespace Hrms.IntegrationTests;

// Each test uses a migrated development database with a single, never committed connection.
public sealed partial class AuthenticationTests : IAsyncLifetime
{
    private readonly string Admin = $"admin-{Guid.NewGuid():N}@example.invalid";
    private readonly string Other = $"other-{Guid.NewGuid():N}@example.invalid";
    private int existing;
    private readonly string password = Guid.NewGuid().ToString("N");
    private readonly SqlConnection db = new(Environment.GetEnvironmentVariable("HRMS_TEST_SQL")
        ?? "Server=lpc:localhost;Database=HRMS_Test;Integrated Security=True;Encrypt=Optional");
    private readonly Mailbox mail = new();
    private readonly WebApplicationFactory<Program> root = new();
    private WebApplicationFactory<Program> host = null!;
    private SqlTransaction transaction = null!;
    private HttpClient client = null!;
    private Authentication auth = null!;
    private AsyncServiceScope scope;
    private int adminId;

    private sealed class Mailbox : IResetEmail
    {
        public string? Token { get; private set; }
        public Task Send(string recipient, string token, CancellationToken ct)
        {
            Token = token;
            return Task.CompletedTask;
        }
    }

    public async Task InitializeAsync()
    {
        await db.OpenAsync();
        transaction = (SqlTransaction)await db.BeginTransactionAsync();
        host = root.WithWebHostBuilder(builder => builder.ConfigureServices(services =>
        {
            services.AddSingleton(new SqlStore(db, transaction));
            services.AddSingleton<Hrms.Application.Features.IDataKeys>(new TestKeys());
            services.AddSingleton<Hrms.Application.Features.Documents.IDocumentStorage>(
                new Hrms.Infrastructure.Documents.LocalDocuments(testFolder));
            services.AddSingleton<Hrms.Application.Features.Documents.IFileInspector>(
                new Hrms.Infrastructure.Documents.WindowsFileInspector(testFolder));
            services.AddSingleton<IResetEmail>(mail);
        }));
        client = host.CreateClient(new() { BaseAddress = new Uri("https://localhost"), HandleCookies = false });
        client.DefaultRequestHeaders.Add("Origin", "https://localhost:4200");
        scope = host.Services.CreateAsyncScope();
        auth = scope.ServiceProvider.GetRequiredService<Authentication>();
        var fixture = await File.ReadAllTextAsync(Path.Combine(AppContext.BaseDirectory, "AccountFixture.sql"));
        await db.ExecuteAsync(fixture, transaction: transaction);
        existing = await db.QuerySingleAsync<int>("#AccountFixture", new
        {
            Email = Admin, PasswordHash = scope.ServiceProvider.GetRequiredService<IPasswords>().Hash(password)
        }, transaction, commandType: CommandType.StoredProcedure);
        if (existing == 0) await auth.Bootstrap(Admin, password, default);
        adminId = (await scope.ServiceProvider.GetRequiredService<ISessions>().Credentials(Admin, null, default))!.UserId;
    }

    public async Task DisposeAsync()
    {
        client.Dispose();
        await scope.DisposeAsync();
        await root.DisposeAsync();
        await transaction.DisposeAsync();
        await db.DisposeAsync();
        if (Directory.Exists(testFolder))
        {
            foreach (var file in Directory.EnumerateFiles(testFolder, "*.bin")) File.Delete(file);
            Directory.Delete(testFolder);
        }
    }

    private Task<HttpResponseMessage> Post(string action, object body) =>
        client.PostAsJsonAsync("/api/v1/auth/" + action, body);

    private readonly Dictionary<string,Queue<string>> recovery = new();
    private async Task<string> SignIn(string? address = null, string? secret = null)
    {
        client.DefaultRequestHeaders.Authorization = null;
        client.DefaultRequestHeaders.Remove("Cookie");
        var email = address ?? Admin;
        var first = await Post("login", new { email, password = secret ?? password });
        Assert.Equal(HttpStatusCode.Accepted, first.StatusCode);
        Assert.False(first.Headers.Contains("Set-Cookie"));
        var challenge = (await first.Content.ReadFromJsonAsync<Challenge>())!;
        var code = challenge.SetupKey == null ? recovery[email].Dequeue() :
            new Totp(Base32Encoding.ToBytes(challenge.SetupKey)).ComputeTotp();
        var response = await Post("verify", new FactorRequest(challenge.Ticket, code));
        var cookie = await Accept(response);
        if (challenge.SetupKey != null)
        {
            var json = JsonSerializer.Deserialize<JsonElement>(await response.Content.ReadAsStringAsync());
            recovery[email] = new(json.GetProperty("recoveryCodes").EnumerateArray().Select(x => x.GetString()!));
        }
        return cookie;
    }

    private async Task<string> Accept(HttpResponseMessage response)
    {
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var content = await response.Content.ReadFromJsonAsync<JsonElement>();
        var header = response.Headers.GetValues("Set-Cookie").Single();
        foreach (var flag in new[] { "httponly", "secure", "samesite=strict", "max-age=604800" })
            Assert.Contains(flag, header, StringComparison.OrdinalIgnoreCase);
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer",
            content.GetProperty("accessToken").GetString());
        return header.Split(';')[0];
    }

    private Task<HttpResponseMessage> WithCookie(string action, string cookie)
    {
        client.DefaultRequestHeaders.Remove("Cookie");
        client.DefaultRequestHeaders.Add("Cookie", cookie);
        return Post(action, new { });
    }

    [Fact]
    public async Task Wrong_password_locks_account_after_five_failures()
    {
        for (var i = 0; i < 5; i++)
            Assert.Equal(HttpStatusCode.Unauthorized, (await Post("login", new { email = Admin, password = "wrong" })).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await Post("login", new { email = Admin, password })).StatusCode);
    }

    [Fact]
    public async Task Replaying_old_cookie_revokes_successor_and_bearer()
    {
        var first = await SignIn();
        var second = await Accept(await WithCookie("refresh", first));
        Assert.NotEqual(first, second);
        Assert.Equal(HttpStatusCode.Unauthorized, (await WithCookie("refresh", first)).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await WithCookie("refresh", second)).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/v1/auth/me")).StatusCode);
    }

    [Fact]
    public async Task Missing_origin_and_foreign_origin_are_denied_then_logout_revokes_session()
    {
        var cookie = await SignIn();
        client.DefaultRequestHeaders.Remove("Origin");
        Assert.Equal(HttpStatusCode.Forbidden, (await WithCookie("refresh", cookie)).StatusCode);
        client.DefaultRequestHeaders.Add("Origin", "https://other.example.invalid");
        Assert.Equal(HttpStatusCode.Forbidden, (await WithCookie("logout", cookie)).StatusCode);
        client.DefaultRequestHeaders.Remove("Origin");
        client.DefaultRequestHeaders.Add("Origin", "https://localhost:4200");
        Assert.Equal(HttpStatusCode.NoContent, (await WithCookie("logout", cookie)).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/v1/auth/me")).StatusCode);
    }

    [Fact]
    public async Task Single_use_reset_does_not_disclose_unknown_account_and_revokes_old_session()
    {
        var cookie = await SignIn();
        Assert.Equal(HttpStatusCode.Accepted, (await Post("forgot-password", new { email = Other })).StatusCode);
        Assert.Null(mail.Token);
        Assert.Equal(HttpStatusCode.Accepted, (await Post("forgot-password", new { email = Admin })).StatusCode);
        Assert.NotNull(mail.Token);
        var reset = new { token = mail.Token, newPassword = Guid.NewGuid().ToString("N") };
        Assert.Equal(HttpStatusCode.NoContent, (await Post("reset-password", reset)).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await WithCookie("refresh", cookie)).StatusCode);
        await SignIn(Admin, reset.newPassword);
        Assert.Equal(HttpStatusCode.Unauthorized, (await Post("reset-password", reset)).StatusCode);
    }

    [Fact]
    public async Task Change_requires_current_password_and_revokes_sessions()
    {
        await SignIn();
        var next = Guid.NewGuid().ToString("N");
        Assert.Equal(HttpStatusCode.BadRequest, (await Post("change-password", new { currentPassword = "wrong", newPassword = next })).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await Post("change-password", new { currentPassword = password, newPassword = next })).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/v1/auth/me")).StatusCode);
        await SignIn(Admin, next);
    }

    [Fact]
    public async Task Expired_signed_jwt_is_rejected_for_live_session()
    {
        await SignIn();
        var bearer = new System.IdentityModel.Tokens.Jwt.JwtSecurityTokenHandler()
            .ReadJwtToken(client.DefaultRequestHeaders.Authorization!.Parameter);
        var family = Guid.Parse(bearer.Claims.Single(c => c.Type == "sid").Value);
        var session = (await scope.ServiceProvider.GetRequiredService<ISessions>().Get(adminId, family, null, default))!;
        var tokens = new Tokens(host.Services.GetRequiredService<Microsoft.IdentityModel.Tokens.SymmetricSecurityKey>(), new Past());
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", tokens.Issue(session));
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/v1/auth/me")).StatusCode);
    }

    private sealed class Past : TimeProvider
    {
        public override DateTimeOffset GetUtcNow() => DateTimeOffset.UtcNow.AddMinutes(-16);
    }

    [Fact]
    public async Task Recovery_is_rate_limited()
    {
        for (int i = 0; i < 5; i++)
            Assert.Equal(HttpStatusCode.Accepted, (await Post("forgot-password", new { email = Other })).StatusCode);
        Assert.Equal(HttpStatusCode.TooManyRequests, (await Post("forgot-password", new { email = Other })).StatusCode);
    }

    [Fact]
    public async Task Expired_refresh_cookie_and_reset_link_are_rejected()
    {
        var cookie = await SignIn();
        await Post("forgot-password", new { email = Admin });
        Assert.NotNull(mail.Token);
        await db.ExecuteAsync("#AccountFixture", new { Email = Admin, Expire = true }, transaction,
            commandType: CommandType.StoredProcedure);
        Assert.Equal(HttpStatusCode.Unauthorized, (await WithCookie("refresh", cookie)).StatusCode);
        var reset = await Post("reset-password", new { token = mail.Token, newPassword = Guid.NewGuid().ToString("N") });
        Assert.Equal(HttpStatusCode.Unauthorized, reset.StatusCode);
    }

    [Fact]
    public async Task Cannot_assign_own_roles()
    {
        await SignIn();
        var mine = await client.GetFromJsonAsync<Account>($"/api/v1/users/{adminId}");
        var response = await client.PutAsJsonAsync($"/api/v1/users/{adminId}/roles",
            new { mine!.RowVer, roleIds = Array.Empty<int>() });
        Assert.Equal(HttpStatusCode.Forbidden, response.StatusCode);
    }

    [Fact]
    public async Task Disabling_an_account_invalidates_issued_tokens()
    {
        await SignIn();
        var id = await Create("users", new { email = Other, password });
        var cookie = await SignIn(Other);
        var bearer = client.DefaultRequestHeaders.Authorization;
        await SignIn();
        var path = $"/api/v1/users/{id}";
        var other = await client.GetFromJsonAsync<Account>(path);
        var changed = await client.PatchAsJsonAsync(path, new AccountEdit(false, null, other!.RowVer));
        Assert.Equal(HttpStatusCode.NoContent, changed.StatusCode);
        client.DefaultRequestHeaders.Authorization = bearer;
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/v1/auth/me")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await WithCookie("refresh", cookie)).StatusCode);
    }

    [Fact]
    public async Task Bootstrap_is_one_time()
    {
        var error = await Assert.ThrowsAsync<SqlException>(() => auth.Bootstrap(Other, password, default));
        Assert.Equal(50409, error.Number);
    }

    private async Task<int> Create(string path, object body)
    {
        var response = await client.PostAsJsonAsync("/api/v1/" + path, body);
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        return (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetInt32();
    }

    [Fact]
    public async Task User_management_role_assignment_and_cross_user_boundaries()
    {
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/v1/users")).StatusCode);
        await SignIn();
        var userId = await Create("users", new { email = Other, password });
        var roleId = await Create("roles", new { name = $"Test-{Guid.NewGuid():N}" });
        var rolePath = $"/api/v1/roles/{roleId}";
        var role = await client.GetFromJsonAsync<Role>(rolePath);
        var grants = new[] { new Grant("Org.Read", "All") };
        Assert.Equal(HttpStatusCode.NoContent, (await client.PutAsJsonAsync(rolePath + "/permissions", new { role!.RowVer, grants })).StatusCode);
        Assert.Equal(grants, (await client.GetFromJsonAsync<Role>(rolePath))!.Grants);
        var path = $"/api/v1/users/{userId}";
        var account = await client.GetFromJsonAsync<Account>(path);
        Assert.Equal(HttpStatusCode.NoContent, (await client.PutAsJsonAsync(path + "/roles",
            new { account!.RowVer, roleIds = new[] { roleId } })).StatusCode);
        Assert.Equal(existing + 2, (await client.GetFromJsonAsync<Page<Account>>("/api/v1/users?pageSize=1"))!.Total);
        await SignIn(Other);
        var profile = await client.GetFromJsonAsync<Profile>($"/api/v1/auth/me?userId={adminId}");
        Assert.Equal(userId, profile!.UserId);
        Assert.Equal(grants, profile.Grants);
        Assert.Equal(HttpStatusCode.Forbidden, (await client.GetAsync($"/api/v1/users/{adminId}?actorUserId={adminId}")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await client.PostAsync($"/api/v1/users/{adminId}/revoke-sessions", null)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await client.GetAsync("/api/v1/roles")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await Post("change-password",
            new { currentPassword = "wrong", newPassword = password, actorUserId = adminId })).StatusCode);
    }
}
