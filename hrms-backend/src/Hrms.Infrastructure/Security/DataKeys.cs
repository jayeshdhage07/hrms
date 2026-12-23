using Azure.Identity;
using Azure.Security.KeyVault.Secrets;
using Hrms.Application;
using Hrms.Application.Features;

namespace Hrms.Infrastructure.Security;

public sealed class DataKeys(bool development, Func<string, string?> setting) : IDataKeys
{
    private readonly Lazy<SecretClient> vault = new(() =>
    {
        var uri = new Uri(setting("Pii:VaultUri") ?? throw new RequestFailure(503));
        if (uri.Scheme != "https" || !uri.Host.EndsWith(".vault.azure.net", StringComparison.OrdinalIgnoreCase))
            throw new RequestFailure(503);
        return new SecretClient(uri, new ManagedIdentityCredential(ManagedIdentityId.SystemAssigned));
    });

    public async Task<DataKey> Resolve(string? version, CancellationToken ct)
    {
        try
        {
            string? encoded;
            if (development)
            {
                version ??= setting("Pii:ActiveVersion");
                if (string.IsNullOrWhiteSpace(version) || !version.All(char.IsAsciiLetterOrDigit)) throw new RequestFailure(503);
                encoded = setting("Pii:Keys:" + version);
            }
            else
            {
                var secret = (await vault.Value.GetSecretAsync("hrms-pii", version, ct)).Value;
                encoded = secret.Value;
                version = secret.Properties.Version;
            }
            var bytes = Convert.FromBase64String(encoded ?? "");
            if (bytes.Length != 32) throw new RequestFailure(503);
            return new DataKey(version, bytes);
        }
        catch (Exception) when (!ct.IsCancellationRequested)
        {
            throw new RequestFailure(503);
        }
    }
}
