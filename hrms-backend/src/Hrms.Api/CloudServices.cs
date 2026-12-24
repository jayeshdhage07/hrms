using Azure.Communication.Email;
using Azure.Identity;
using Azure.Storage.Blobs;
using Hrms.Application.Features;
using Hrms.Application.Features.Documents;
using Hrms.Infrastructure.Documents;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Caching.Memory;

namespace Hrms.Api;

internal static class CloudServices
{
    public static bool Enabled(IConfiguration config) => !string.IsNullOrWhiteSpace(config["Cloud:Storage"]);
    public static bool Staging(IConfiguration config) => Enabled(config) &&
        string.Equals(config["WEBSITE_SLOT_NAME"], "staging", StringComparison.OrdinalIgnoreCase);
    public static ManagedIdentityCredential Identity() => new(ManagedIdentityId.SystemAssigned);

    public static async Task ConfigureCloudAsync(this WebApplicationBuilder builder)
    {
        var config = builder.Configuration;
        if (!Enabled(config))
        {
            if (!string.IsNullOrEmpty(config["WEBSITE_INSTANCE_ID"]))
                throw new InvalidOperationException("Missing managed storage settings.");
            return;
        }

        string Required(string name) => config[name] is { Length: > 0 } value
            ? value : throw new InvalidOperationException($"Missing {name}.");
        Uri Endpoint(string name, string suffix)
        {
            var uri = new Uri(Required(name));
            if (uri.Scheme != "https" || !uri.Host.EndsWith(suffix, StringComparison.OrdinalIgnoreCase)
                || uri.PathAndQuery != "/" || uri.UserInfo.Length != 0) throw new InvalidOperationException(name);
            return uri;
        }
        var sql = new SqlConnectionStringBuilder(config.GetConnectionString("Hrms"));
        if (!OperatingSystem.IsLinux() || !builder.Environment.IsProduction() ||
            string.IsNullOrEmpty(config["WEBSITE_INSTANCE_ID"]) ||
            sql.Authentication != SqlAuthenticationMethod.ActiveDirectoryManagedIdentity || sql.TrustServerCertificate ||
            sql.Encrypt == SqlConnectionEncryptOption.Optional)
            throw new InvalidOperationException("Azure requires Linux App Service and encrypted managed identity SQL.");

        var credential = Identity();
        var storage = new BlobServiceClient(Endpoint("Cloud:Storage", ".blob.core.windows.net"), credential);
        var incoming = new BlobServiceClient(Endpoint("Cloud:Quarantine", ".blob.core.windows.net"), credential)
            .GetBlobContainerClient("incoming");
        var documents = storage.GetBlobContainerClient("documents");
        var protection = storage.GetBlobContainerClient("protection").GetBlobClient("keys.xml");
        var corpus = storage.GetBlobContainerClient("configuration").GetBlobClient("blocked-sha256.txt");
        var vault = Endpoint("Pii:VaultUri", ".vault.azure.net");
        var services = builder.Services;
        services.AddMemoryCache();
        services.AddSingleton(new Dependencies(documents, incoming, corpus));
        services.AddSingleton<IDocumentStorage>(new BlobDocuments(documents));
        services.AddSingleton<IFileInspector>(new AzureFileInspector(incoming));
        services.AddSingleton(new EmailClient(Endpoint("Cloud:MailEndpoint", ".communication.azure.com"), credential));
        services.AddDataProtection().SetApplicationName(Required("Cloud:App"))
            .PersistKeysToAzureBlobStorage(protection)
            .ProtectKeysWithAzureKeyVault(new Uri(vault, "keys/hrms-protection"), credential);

        using var deadline = new CancellationTokenSource(TimeSpan.FromSeconds(60));
        var path = Path.GetTempFileName();
        try
        {
            await corpus.DownloadToAsync(path, deadline.Token);
            var source = new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string, string?>
                { ["Auth:BlockedHashesFile"] = path }).Build();
            services.AddSingleton<Hrms.Application.IPasswordScreen>(new Security.PasswordScreen(source, builder.Environment));
        }
        finally { File.Delete(path); }
    }

    internal sealed record Dependencies(BlobContainerClient Documents, BlobContainerClient Incoming, BlobClient Corpus);

    public static async Task<IResult> ReadyAsync(SqlConnection db, Dependencies blobs, IDataKeys keys,
        IDataProtectionProvider provider, IMemoryCache cache, CancellationToken ct)
    {
        if (cache.TryGetValue("ready", out _)) return Results.Ok();
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeout.CancelAfter(TimeSpan.FromSeconds(10));
        var token = timeout.Token;
        try
        {
            await db.OpenAsync(token);
            using var key = await keys.Resolve(null, token);
            await blobs.Corpus.GetPropertiesAsync(cancellationToken: token);
            await blobs.Documents.GetPropertiesAsync(cancellationToken: token);
            await blobs.Incoming.GetPropertiesAsync(cancellationToken: token);
            var probe = provider.CreateProtector("HRMS.Readiness");
            if (probe.Unprotect(probe.Protect("ready")) != "ready" || !AzureFileInspector.Installed)
                return Results.StatusCode(503);
            cache.Set("ready", true, TimeSpan.FromSeconds(20));
            return Results.Ok();
        }
        catch (Exception) when (!ct.IsCancellationRequested) { return Results.StatusCode(503); }
    }

    // Operator process only. The web identity cannot execute dbo.usp_Administrator_Bootstrap.
    public static async Task ConnectOperatorAsync(IServiceProvider services, IConfiguration secrets, CancellationToken ct)
    {
        string server = secrets["Bootstrap:AzureServer"] ?? "";
        string database = secrets["Bootstrap:AzureDatabase"] ?? "";
        if (!System.Text.RegularExpressions.Regex.IsMatch(server, @"^sql-hrms-(dev|prod)-[a-z0-9]+\.database\.windows\.net\z") ||
            database != (server.StartsWith("sql-hrms-prod-", StringComparison.Ordinal) ? "HRMS_Prod" : "HRMS_Dev") ||
            !File.Exists(secrets["Auth:BlockedHashesFile"]) || new FileInfo(secrets["Auth:BlockedHashesFile"]!).Length == 0)
            throw new InvalidOperationException("Check bootstrap target and password screen.");
        var db = services.GetRequiredService<SqlConnection>();
        db.ConnectionString = new SqlConnectionStringBuilder { DataSource = server, InitialCatalog = database,
            Encrypt = SqlConnectionEncryptOption.Mandatory, TrustServerCertificate = false }.ConnectionString;
        db.AccessToken = (await new AzureCliCredential().GetTokenAsync(new(["https://database.windows.net/.default"]), ct)).Token;
        await db.OpenAsync(ct);
    }
}
