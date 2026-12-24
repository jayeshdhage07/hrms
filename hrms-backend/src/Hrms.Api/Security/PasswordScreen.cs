using System.Security.Cryptography;
using System.Text;
using Hrms.Application;

namespace Hrms.Api.Security;

// Local only. The configured corpus contains one upper-case SHA-256 digest per line.
public sealed class PasswordScreen : IPasswordScreen
{
    private readonly HashSet<string> hashes = new(StringComparer.OrdinalIgnoreCase);

    public PasswordScreen(IConfiguration config, IHostEnvironment environment)
    {
        if (config["Auth:BlockedHashesFile"] is { Length: > 0 } file)
        {
            foreach (var line in File.ReadLines(file))
            {
                var hash = line.Trim();
                if (hash.Length != 64 || !hash.All(char.IsAsciiHexDigit))
                    throw new InvalidOperationException("Invalid password screen file.");
                hashes.Add(hash);
            }
        }
        if (!environment.IsDevelopment() && hashes.Count == 0)
            throw new InvalidOperationException("Configure an offline compromised-password list before deployment.");
    }

    public void Check(string password)
    {
        var value = password.ToLowerInvariant();
        var compact = new string(value.Where(char.IsAsciiLetterOrDigit).ToArray());
        if (hashes.Contains(Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(password)))) ||
            value.Distinct().Count() < 4 || compact.Length > 0 && compact.All(char.IsAsciiDigit) &&
                "123456789012345678901234567890".Contains(compact, StringComparison.Ordinal) ||
            new[] { "password", "qwerty", "letmein", "welcome", "administrator", "iloveyou", "hrms" }
                .Any(word => compact.StartsWith(word, StringComparison.Ordinal) &&
                    compact.Replace(word, "", StringComparison.Ordinal).All(char.IsAsciiDigit)))
            throw new RequestFailure(422);
    }
}
