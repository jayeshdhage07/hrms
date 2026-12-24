using System.Security.Cryptography;
using System.Text.RegularExpressions;

namespace Hrms.Application.Features.Documents;

public sealed record Document(int EmployeeDocumentId, int EmployeeId, string DocumentType, bool IsIdentity,
    bool ReleasedToEmployee, int VersionNumber, DateTime CreatedAtUtc, byte[] RowVer);
public sealed record StoredFile(int EmployeeId, Guid StorageKey, string? KeyVersion, string? FileExtension, int? SizeBytes);
public sealed record Upload(string DocumentType, bool IsIdentity, bool ReleasedToEmployee, bool RedactionConfirmed);
public sealed record Download(string Extension, string MediaType, byte[] Data);

public interface IDocuments
{
    Task<Page<Document>> ListDocuments(int actor, int employeeId, PageOptions page, CancellationToken ct);
    Task Prepare(int actor, int employeeId, bool isIdentity, CancellationToken ct);
    Task<Saved> Register(int actor, StoredFile file, Upload data, CancellationToken ct);
    Task<StoredFile> Content(int actor, int documentId, CancellationToken ct);
    Task Retire(int actor, int documentId, byte[] rowVer, CancellationToken ct);
}

public interface IDocumentStorage
{
    Task Write(Guid key, byte[] encrypted, CancellationToken ct);
    Task<byte[]> Read(Guid key, CancellationToken ct);
    Task Discard(Guid key, CancellationToken ct);
}

public interface IFileInspector
{
    Task<byte[]> Inspect(byte[] data, string extension, CancellationToken ct);
}

public sealed class DocumentService(IDocuments store, IDocumentStorage storage, IFileInspector inspector, IDataKeys keys)
{
    public const int Limit = 10 * 1024 * 1024;
    private static string MediaType(string extension) => extension switch
    {
        "pdf" => "application/pdf", "png" => "image/png", "jpg" or "jpeg" => "image/jpeg",
        _ => throw new RequestFailure(415)
    };

    private static bool Matches(string extension, ReadOnlySpan<byte> data) => extension switch
    {
        "pdf" => data.StartsWith("%PDF-"u8) && data[^Math.Min(data.Length, 1024)..].IndexOf("%%EOF"u8) >= 0,
        "png" => data.StartsWith(new byte[] { 137,80,78,71,13,10,26,10 }) &&
            data.EndsWith(new byte[] { 73,69,78,68,174,66,96,130 }),
        "jpg" or "jpeg" => data.StartsWith(new byte[] { 255,216,255 }) && data.EndsWith(new byte[] { 255,217 }),
        _ => false
    };

    public Task<Page<Document>> List(int actor, int employeeId, Listing query, CancellationToken ct) =>
        store.ListDocuments(actor, employeeId, query.Validate("CreatedAtUtc", "DocumentType"), ct);

    public async Task<Saved> UploadFile(int actor, int id, Upload info, string extension, string mediaType,
        Stream content, long length, CancellationToken ct)
    {
        if (length is <= 0 or > Limit) throw new RequestFailure(413);
        if (!info.RedactionConfirmed || string.IsNullOrWhiteSpace(info.DocumentType) ||
            info.DocumentType.Length > 80 || Regex.IsMatch(info.DocumentType, @"(?:\d[\s-]*){12}"))
            throw new RequestFailure(400);
        if (MediaType(extension) != mediaType) throw new RequestFailure(415);
        await store.Prepare(actor, id, info.IsIdentity, ct);
        var bytes = new byte[length];
        var key = Guid.NewGuid();
        try
        {
            await content.ReadExactlyAsync(bytes, ct);
            if (!Matches(extension, bytes)) throw new RequestFailure(415);
            var clean = await inspector.Inspect(bytes, extension, ct);
            CryptographicOperations.ZeroMemory(bytes);
            bytes = clean;
            if (bytes.Length is <= 0 or > Limit || !Matches(extension, bytes)) throw new RequestFailure(422);
            using var secret = await keys.Resolve(null, ct);
            var encrypted = Envelope.Seal(secret, id, $"document/{key:N}", bytes);
            await storage.Write(key, encrypted, ct);
            try
            {
                return await store.Register(actor, new(id, key, secret.Version, extension, bytes.Length), info, ct);
            }
            catch
            {
                // Clean up even if the HTTP request was cancelled.
                using var cleanup = new CancellationTokenSource(TimeSpan.FromSeconds(10));
                await storage.Discard(key, cleanup.Token);
                throw;
            }
        }
        finally { CryptographicOperations.ZeroMemory(bytes); }
    }

    public async Task<Download> Download(int actor, int documentId, CancellationToken ct)
    {
        var file = await store.Content(actor, documentId, ct);
        if (file.FileExtension == null || file.KeyVersion == null) throw new RequestFailure(404);
        using var key = await keys.Resolve(file.KeyVersion, ct);
        var encrypted = await storage.Read(file.StorageKey, ct);
        if (encrypted.Length != file.SizeBytes + 28) throw new RequestFailure(500);
        return new(file.FileExtension, MediaType(file.FileExtension),
            Envelope.Open(key, file.EmployeeId, $"document/{file.StorageKey:N}", encrypted));
    }

    public Task Retire(int actor, int documentId, byte[] version, CancellationToken ct)
    {
        Validation.Version(version);
        return store.Retire(actor, documentId, version, ct);
    }
}
