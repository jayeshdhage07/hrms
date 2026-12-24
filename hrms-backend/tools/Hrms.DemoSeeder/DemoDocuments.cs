using System.Security.Cryptography;
using System.Text;
using Hrms.Application.Features.Documents;
using Hrms.Infrastructure.Documents;

namespace Hrms.DemoSeeder;

// Inspect before opening the write transaction. UploadFile must receive the same inspected PDF.
internal sealed class DemoDocuments(string root) : IDocumentStorage, IFileInspector
{
    private readonly LocalDocuments storage = new(Path.Combine(root, "documents"));
    private readonly WindowsFileInspector inspector = new(Path.Combine(root, "quarantine"));
    private readonly List<Guid> written = [];
    private readonly System.Collections.Concurrent.ConcurrentDictionary<string, byte[]> inspected = new();

    public async Task Prepare(CancellationToken ct)
    {
        var files = Enumerable.Range(1, 50).Select(i => Pdf(i, false))
            .Concat(Enumerable.Range(1, 25).Select(i => Pdf(i, true))).ToArray();
        int count = 0;
        await Parallel.ForEachAsync(files, new ParallelOptions { MaxDegreeOfParallelism = 2, CancellationToken = ct },
            async (bytes, token) =>
            {
                inspected[Convert.ToHexString(SHA256.HashData(bytes))] = await inspector.Inspect(bytes, "pdf", token);
                int done = Interlocked.Increment(ref count);
                if (done % 15 == 0) Console.WriteLine($"Inspected {done}/75 PDFs.");
            });
    }

    public Task<byte[]> Inspect(byte[] data, string extension, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        if (extension != "pdf" || !inspected.TryGetValue(Convert.ToHexString(SHA256.HashData(data)), out var clean))
            throw new InvalidDataException();
        return Task.FromResult(clean.ToArray());
    }

    public async Task Write(Guid key, byte[] encrypted, CancellationToken ct)
    {
        await storage.Write(key, encrypted, ct);
        written.Add(key);
    }

    public Task<byte[]> Read(Guid key, CancellationToken ct) => storage.Read(key, ct);
    public Task Discard(Guid key, CancellationToken ct) => storage.Discard(key, ct);

    public async Task Cleanup()
    {
        foreach (var key in written) await storage.Discard(key, CancellationToken.None);
    }

    public async Task Upload(DocumentService service, int actor, int id, int number, bool restricted, CancellationToken ct)
    {
        var file = Pdf(number, restricted);
        var info = new Upload(restricted ? "Onboarding note" : "Welcome letter", false, !restricted, true);
        using var content = new MemoryStream(file);
        var saved = await service.UploadFile(actor, id, info, "pdf", "application/pdf", content, file.Length, ct);
        var download = await service.Download(actor, saved.Id, ct);
        if (!inspected[Convert.ToHexString(SHA256.HashData(file))].AsSpan().SequenceEqual(download.Data)) throw new InvalidDataException();
    }

    private static byte[] Pdf(int number, bool restricted)
    {
        var title = restricted ? "Onboarding note" : "Welcome to Sahyadri";
        var message = restricted ? "HR copy only. Check that this note stays private."
            : "Your sample welcome letter is available in Employee Documents.";
        var page = $"0.05 0.22 0.30 rg 0 700 595 142 re f\n" +
            "BT /F 14 Tf 1 1 1 rg 48 776 Td (Sahyadri Technologies Pvt. Ltd.) Tj\n" +
            $"/F 24 Tf 0 -46 Td ({title}) Tj 0.05 0.22 0.30 rg\n" +
            $"/F 16 Tf 0 -90 Td (Employee   EMP{number:000}) Tj\n" +
            $"/F 13 Tf 0 -42 Td ({message}) Tj\n" +
            "0 -36 Td (This document is for HRMS development and UI testing only.) Tj\n" +
            "0.6 0.2 0.1 rg 0 -460 Td (DEMO   /   Fictional employee record) Tj ET\n";
        string[] objects =
        [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F 4 0 R >> >> /Contents 5 0 R >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            $"<< /Length {page.Length} >>\nstream\n{page}endstream"
        ];
        // ASCII only, so string lengths equal PDF byte offsets.
        var pdf = new StringBuilder("%PDF-1.4\n");
        var xref = new StringBuilder($"xref\n0 {objects.Length + 1}\n0000000000 65535 f \n");
        for (int i = 0; i < objects.Length; i++)
        {
            xref.Append($"{pdf.Length:D10} 00000 n \n");
            pdf.Append($"{i + 1} 0 obj\n{objects[i]}\nendobj\n");
        }
        int start = pdf.Length;
        pdf.Append(xref).Append($"trailer\n<< /Size {objects.Length + 1} /Root 1 0 R >>\nstartxref\n{start}\n%%EOF\n");
        return Encoding.ASCII.GetBytes(pdf.ToString());
    }
}
