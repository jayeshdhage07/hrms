using Hrms.Api;
using Hrms.Api.Security;
using Hrms.Application;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Microsoft.Extensions.Hosting;

namespace Hrms.IntegrationTests;

public sealed class TestApiFactory : WebApplicationFactory<Program>
{
    internal static string Connection => Validate(Environment.GetEnvironmentVariable("HRMS_TEST_SQL")
        ?? "Server=lpc:localhost;Database=HRMS_Test;Integrated Security=True;Encrypt=Optional");

    internal static string Validate(string connection)
    {
        var sql = new SqlConnectionStringBuilder(connection);
        if (sql.InitialCatalog != "HRMS_Test" || !sql.IntegratedSecurity ||
            sql.DataSource.ToLowerInvariant() is not ("lpc:localhost" or "localhost" or "." or "(local)") ||
            sql.AttachDBFilename.Length != 0 || sql.FailoverPartner.Length != 0)
            throw new InvalidOperationException("Tests require the local HRMS_Test database with Windows authentication.");
        return sql.ConnectionString;
    }

    internal string Queue { get; } = Path.Combine(Path.GetTempPath(), $"hrms-test-mail-{Guid.NewGuid():N}");

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        builder.UseEnvironment("Development");
        builder.ConfigureAppConfiguration((_, config) => config.AddInMemoryCollection(new Dictionary<string, string?>
        {
            ["ConnectionStrings:Hrms"] = Connection,
            ["Mail:QueueDirectory"] = Queue,
            ["Mail:Host"] = "",
            ["Mail:Password"] = "",
            ["Auth:Origin"] = "https://localhost:4200"
        }));
        builder.ConfigureServices(services =>
        {
            foreach (var worker in services.Where(d => d.ServiceType == typeof(IHostedService) &&
                (d.ImplementationType == typeof(ExitExpiry) || d.ImplementationType == typeof(ResetMailWorker))).ToArray())
                services.Remove(worker);
            services.RemoveAll<ResetMail>();
            services.RemoveAll<IResetEmail>();
            services.AddSingleton<IResetEmail, UnexpectedMail>();
            services.RemoveAll<SqlConnection>();
            services.AddScoped(_ => new SqlConnection(Connection));
            services.AddDataProtection().UseEphemeralDataProtectionProvider();
        });
    }

    private sealed class UnexpectedMail : IResetEmail
    {
        public Task Send(string recipient, string token, CancellationToken ct) =>
            throw new InvalidOperationException("Register a test mailbox before requesting email.");
    }
}
