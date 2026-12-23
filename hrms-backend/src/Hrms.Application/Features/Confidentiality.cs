using System.Security.Cryptography;
using System.Text;

namespace Hrms.Application.Features;

public sealed record DataKey(string Version, byte[] Bytes) : IDisposable
{
    public void Dispose() => CryptographicOperations.ZeroMemory(Bytes);
}

public interface IDataKeys
{
    Task<DataKey> Resolve(string? version, CancellationToken ct);
}

// Each independent envelope binds ciphertext to the employee, field and key version.
public static class Envelope
{
    private const int Nonce = 12, Tag = 16;
    private static byte[] Context(DataKey key, int id, string field) =>
        Encoding.UTF8.GetBytes(FormattableString.Invariant($"HRMS|{id}|{field}|{key.Version}"));

    public static byte[] Seal(DataKey key, int id, string field, ReadOnlySpan<byte> plain)
    {
        var result = new byte[Nonce + Tag + plain.Length];
        RandomNumberGenerator.Fill(result.AsSpan(0, Nonce));
        using var aes = new AesGcm(key.Bytes, Tag);
        aes.Encrypt(result.AsSpan(0, Nonce), plain, result.AsSpan(Nonce + Tag),
            result.AsSpan(Nonce, Tag), Context(key, id, field));
        return result;
    }

    public static byte[] Open(DataKey key, int id, string field, byte[] bytes)
    {
        if (bytes.Length < Nonce + Tag) throw new RequestFailure(500);
        using var aes = new AesGcm(key.Bytes, Tag);
        var plain = new byte[bytes.Length - Nonce - Tag];
        try
        {
            aes.Decrypt(bytes.AsSpan(0, Nonce), bytes.AsSpan(Nonce + Tag), bytes.AsSpan(Nonce, Tag),
                plain, Context(key, id, field));
            return plain;
        }
        catch (CryptographicException) { throw new RequestFailure(500); }
    }

    public static string? Mask(DataKey key, int id, string field, byte[]? bytes)
    {
        if (bytes is null) return null;
        var plain = Open(key, id, field, bytes);
        try { return "••••" + (plain.Length > 4 ? Encoding.UTF8.GetString(plain[^4..]) : ""); }
        finally { CryptographicOperations.ZeroMemory(plain); }
    }

    public static byte[]? Replace(DataKey key, int id, string field, string? value, DataKey? old, byte[]? prior)
    {
        if (string.IsNullOrWhiteSpace(value) && prior == null) return null;
        var plain = string.IsNullOrWhiteSpace(value) ? Open(old!, id, field, prior!) : Encoding.UTF8.GetBytes(value);
        try { return Seal(key, id, field, plain); }
        finally { CryptographicOperations.ZeroMemory(plain); }
    }
}
