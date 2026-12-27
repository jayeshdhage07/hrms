using Azure.Monitor.OpenTelemetry.AspNetCore;
using Hrms.Api.Security;
using Hrms.Api;
using Hrms.Application;
using Microsoft.Data.SqlClient;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers();
builder.Services.AddOpenApi();
builder.Services.AddHealthChecks();
builder.Services.AddProblemDetails(options =>
{
    options.CustomizeProblemDetails = context =>
        context.ProblemDetails.Extensions["traceId"] = context.HttpContext.TraceIdentifier;
});

BrowserSecurity.Configure(builder);
builder.AddHrmsSecurity();
builder.AddWorkforce();
await builder.ConfigureCloudAsync();

if (!string.IsNullOrWhiteSpace(builder.Configuration["APPLICATIONINSIGHTS_CONNECTION_STRING"]))
{
    builder.Services.AddOpenTelemetry().UseAzureMonitor(options =>
    {
        if (CloudServices.Enabled(builder.Configuration))
            options.Credential = CloudServices.Identity();
    });
}

var app = builder.Build();

if (args is ["bootstrap"] or ["bootstrap-azure"])
{
    if (!app.Environment.IsDevelopment())
        throw new InvalidOperationException("Bootstrap requires Development user-secrets.");
    var secrets = new ConfigurationBuilder().AddUserSecrets<Program>().Build();
    await using var scope = app.Services.CreateAsyncScope();
    try
    {
        if (args[0] == "bootstrap-azure")
            await CloudServices.ConnectOperatorAsync(scope.ServiceProvider, secrets, app.Lifetime.ApplicationStopping);
        await scope.ServiceProvider.GetRequiredService<Authentication>().Bootstrap(
            secrets["Bootstrap:Email"] ?? "", secrets["Bootstrap:Password"] ?? "", app.Lifetime.ApplicationStopping);
        app.Logger.LogInformation("First administrator created. Remove bootstrap secrets now.");
    }
    catch (Exception ex) when (ex is RequestFailure or SqlException)
    {
        app.Logger.LogError("Bootstrap refused. Check secrets, database permissions and initialization state.");
        Environment.ExitCode = 1;
    }
    return;
}

_ = app.Services.GetRequiredService<IPasswordScreen>();
app.UseForwardedHeaders();
app.Use(BrowserSecurity.Headers);
app.UseExceptionHandler();
app.UseStatusCodePages();

if (app.Environment.IsDevelopment())
{
    app.MapOpenApi().AllowAnonymous();
}
else
{
    app.UseHsts();
    // The managed ingress terminates TLS and enforces httpsOnly before forwarding.
    if (!CloudServices.Enabled(app.Configuration)) app.UseHttpsRedirection();
}

app.UseRouting();
app.UseMiddleware<RequestSecurity>();
app.UseAuthentication();
app.UseRateLimiter();
app.UseAuthorization();
app.MapControllers();
if (CloudServices.Enabled(app.Configuration))
    app.MapGet("/api/v1/ready", CloudServices.ReadyAsync).AllowAnonymous().RequireRateLimiting("ready");
app.MapHealthChecks("/api/v1/health").AllowAnonymous();

app.Logger.LogInformation("Starting HRMS API in {Environment}", app.Environment.EnvironmentName);
app.Run();

public partial class Program;
