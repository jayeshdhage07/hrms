using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;
using System.Text.Encodings.Web;
using System.Text.Json;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Hosting;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

namespace Hrms.IntegrationTests;

public sealed class ApiTests(TestApiFactory factory)
    : IClassFixture<TestApiFactory>
{
    [Fact]
    public void Test_host_is_isolated_from_development_services()
    {
        using var scope = factory.Services.CreateScope();
        var services = scope.ServiceProvider;
        Assert.Equal("HRMS_Test", services.GetRequiredService<SqlConnection>().Database);
        var settings = services.GetRequiredService<IConfiguration>();
        Assert.Equal(TestApiFactory.Connection, settings.GetConnectionString("Hrms"));
        Assert.Equal(factory.Queue, settings["Mail:QueueDirectory"]);
        Assert.DoesNotContain(services.GetServices<IHostedService>(),
            service => service is Hrms.Api.ExitExpiry or Hrms.Api.Security.ResetMailWorker or Hrms.Api.Security.ResetMail);
        Assert.IsNotType<Hrms.Api.Security.ResetMail>(services.GetRequiredService<Hrms.Application.IResetEmail>());
    }

    [Theory]
    [InlineData("Server=localhost;Database=HRMS_Dev;Integrated Security=True")]
    [InlineData("Server=localhost;Database=HRMS_Prod;Integrated Security=True")]
    [InlineData("Server=remote;Database=HRMS_Test;Integrated Security=True")]
    [InlineData("Server=localhost;Database=HRMS_Test;User ID=x")]
    public void Unsafe_test_connection_is_rejected_before_open(string connection) =>
        Assert.Throws<InvalidOperationException>(() => TestApiFactory.Validate(connection));

    [Fact]
    public async Task Anonymous_health_probe_does_not_need_a_database()
    {
        using var client = factory.CreateClient();
        Assert.Equal("Healthy", await client.GetStringAsync("/api/v1/health"));
    }

    [Fact]
    public async Task Development_document_describes_the_versioned_controller()
    {
        using var client = factory.CreateClient();
        var document = await client.GetFromJsonAsync<JsonElement>("/openapi/v1.json");
        Assert.True(document.GetProperty("paths").TryGetProperty("/api/v1/system/version", out _));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("Bearer invalid")]
    public async Task Fallback_policy_protects_an_unannotated_action(string? credentials)
    {
        using var client = factory.CreateClient();
        if (credentials is not null)
        {
            client.DefaultRequestHeaders.Add("Authorization", credentials);
        }

        using var response = await client.GetAsync("/api/v1/system/version");
        await AssertProblem(response, HttpStatusCode.Unauthorized);
    }

    [Fact]
    public async Task Missing_permission_returns_forbidden_for_authenticated_user()
    {
        using var host = factory.WithWebHostBuilder(builder => builder.ConfigureServices(services =>
        {
            services.AddAuthentication("Fixture")
                .AddScheme<AuthenticationSchemeOptions, FixtureAuthentication>("Fixture", _ => { });
            services.AddAuthorization(options => options.AddPolicy("Fixture.Read",
                policy => policy.RequireClaim("permission", "Fixture.Read")));
            services.AddControllers().AddApplicationPart(typeof(PermissionProbeController).Assembly);
        }));

        using var client = host.CreateClient();
        using var authenticated = await client.GetAsync("/api/v1/system/version");
        Assert.Equal(HttpStatusCode.OK, authenticated.StatusCode);
        using var response = await client.GetAsync("/test/permission");
        await AssertProblem(response, HttpStatusCode.Forbidden);
    }

    private static async Task AssertProblem(HttpResponseMessage response, HttpStatusCode expected)
    {
        Assert.Equal(expected, response.StatusCode);
        Assert.Equal("application/problem+json", response.Content.Headers.ContentType?.MediaType);
        var problem = await response.Content.ReadFromJsonAsync<ProblemDetails>();
        Assert.Equal((int)expected, problem?.Status);
        Assert.True(problem!.Extensions.ContainsKey("traceId"));
    }
}

// Only the isolated test host above registers this controller and scheme.
[ApiController]
[Route("test/permission")]
[Authorize(Policy = "Fixture.Read")]
public sealed class PermissionProbeController : ControllerBase
{
    [HttpGet]
    public IActionResult Get() => Ok();
}

internal sealed class FixtureAuthentication(
    IOptionsMonitor<AuthenticationSchemeOptions> options, ILoggerFactory logger, UrlEncoder encoder)
    : AuthenticationHandler<AuthenticationSchemeOptions>(options, logger, encoder)
{
    protected override Task<AuthenticateResult> HandleAuthenticateAsync()
    {
        var principal = new ClaimsPrincipal(new ClaimsIdentity(Scheme.Name));
        return Task.FromResult(AuthenticateResult.Success(new AuthenticationTicket(principal, Scheme.Name)));
    }
}
