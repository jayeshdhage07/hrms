using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;
using System.Text.Encodings.Web;
using System.Text.Json;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

namespace Hrms.IntegrationTests;

public sealed class ApiTests(WebApplicationFactory<Program> factory)
    : IClassFixture<WebApplicationFactory<Program>>
{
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
