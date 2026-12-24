using Azure.Storage.Blobs;
using Hrms.Application;
using Hrms.Application.Features.Documents;

namespace Hrms.Infrastructure.Documents;

public sealed class BlobDocuments(BlobContainerClient documents) : IDocumentStorage
{
    private BlobClient File(Guid id) => documents.GetBlobClient($"{id:N}.bin");

    public async Task Write(Guid key, byte[] encrypted, CancellationToken ct)
    {
        using var source = new MemoryStream(encrypted, writable: false);
        await File(key).UploadAsync(source, overwrite: false, cancellationToken: ct);
    }

    public async Task<byte[]> Read(Guid key, CancellationToken ct)
    {
        try
        {
            var response = await File(key).DownloadStreamingAsync(cancellationToken: ct);
            await using var input = response.Value.Content;
            var length = response.Value.Details.ContentLength;
            if (length is < 29 or > DocumentService.Limit + 28) throw new RequestFailure(404);
            var encrypted = new byte[length];
            await input.ReadExactlyAsync(encrypted, ct);
            return encrypted;
        }
        catch (Azure.RequestFailedException ex) when (ex.Status == 404) { throw new RequestFailure(404); }
    }

    public async Task Discard(Guid key, CancellationToken ct) =>
        await File(key).DeleteIfExistsAsync(cancellationToken: ct);
}
