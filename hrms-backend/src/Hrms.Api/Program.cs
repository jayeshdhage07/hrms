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

if (!string.IsNullOrWhiteSpace(builder.Configuration["APPLICATIONINSIGHTS_CONNECTION_STRING"]))
{
    builder.Services.AddOpenTelemetry().UseAzureMonitor();
}

var app = builder.Build();

if (args is ["bootstrap"])
{
    if (!app.Environment.IsDevelopment())
        throw new InvalidOperationException("Bootstrap requires Development user-secrets.");
    var secrets = new ConfigurationBuilder().AddUserSecrets<Program>().Build();
    await using var scope = app.Services.CreateAsyncScope();
    try
    {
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
    app.UseHttpsRedirection();
}

app.UseRouting();
app.UseRateLimiter();
app.UseMiddleware<RequestSecurity>();
app.UseAuthentication();
app.UseAuthorization();
app.MapControllers();
app.MapHealthChecks("/api/v1/health").AllowAnonymous();

app.Logger.LogInformation("Starting HRMS API in {Environment}", app.Environment.EnvironmentName);
app.Run();

public partial class Program;
