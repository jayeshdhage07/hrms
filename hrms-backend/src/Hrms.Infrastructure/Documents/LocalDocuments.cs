using Hrms.Application;
using Hrms.Application.Features.Documents;

namespace Hrms.Infrastructure.Documents;

public sealed class LocalDocuments(string root) : IDocumentStorage
{
    private string FilePath(Guid key) => Path.Combine(root, $"{key:N}.bin");

    public async Task Write(Guid key, byte[] encrypted, CancellationToken ct)
    {
        Directory.CreateDirectory(root);
        var path = FilePath(key);
        await using var stream = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None, 81920,
            FileOptions.Asynchronous);
        try
        {
            await stream.WriteAsync(encrypted, ct);
            await stream.FlushAsync(ct);
        }
        catch
        {
            await stream.DisposeAsync();
            File.Delete(path);
            throw;
        }
    }

    public async Task<byte[]> Read(Guid key, CancellationToken ct)
    {
        var info = new FileInfo(FilePath(key));
        if (!info.Exists || info.Length > DocumentService.Limit + 28) throw new RequestFailure(404);
        return await File.ReadAllBytesAsync(info.FullName, ct);
    }

    public Task Discard(Guid key, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        File.Delete(FilePath(key));
        return Task.CompletedTask;
    }
}
