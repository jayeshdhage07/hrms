using System.Diagnostics;
using System.Text;
using System.Text.RegularExpressions;
using Azure.Storage.Blobs;
using Hrms.Application;
using Hrms.Application.Features.Documents;

namespace Hrms.Infrastructure.Documents;

public sealed class AzureFileInspector(BlobContainerClient incoming) : IFileInspector
{
    private readonly SemaphoreSlim gate = new(1);
    private static readonly Regex Identifier = new(@"(?<!\d)\d{4}[ -]?\d{4}[ -]?\d{4}(?!\d)",
        RegexOptions.CultureInvariant, TimeSpan.FromSeconds(2));
    private static readonly string Root = Path.Combine(AppContext.BaseDirectory, "inspector");
    public static bool Installed => new[] { "inspect.sh", "ld-linux-x86-64.so.2", "pdfinfo", "pdftoppm",
        "pdftotext", "pngtopam", "jpegtopnm", "pnmtopng", "pnmtojpeg", "tesseract", "eng.traineddata" }
        .All(file => File.Exists(Path.Combine(Root, file)));

    public static bool Clean(IDictionary<string, string> tags)
    {
        var results = tags.Where(pair => string.Equals(pair.Key, "Malware Scanning scan result",
            StringComparison.OrdinalIgnoreCase)).Select(pair => pair.Value).ToArray();
        if (results.Length == 0) return false;
        if (results.Length != 1) throw new RequestFailure(503);
        var verdict = results[0];
        return verdict switch
        {
            "No threats found" => true,
            "Malicious" => throw new RequestFailure(422),
            _ => throw new RequestFailure(503)
        };
    }

    public async Task<byte[]> Inspect(byte[] data, string extension, CancellationToken ct)
    {
        if (extension is not ("pdf" or "jpg" or "jpeg" or "png")) throw new RequestFailure(415);
        if (Identifier.IsMatch(Encoding.Latin1.GetString(data))) throw new RequestFailure(422);
        if (!Installed || !await gate.WaitAsync(0, ct)) throw new RequestFailure(503);
        using var deadline = CancellationTokenSource.CreateLinkedTokenSource(ct);
        deadline.CancelAfter(TimeSpan.FromSeconds(36));
        try
        {
            await ScanAsync(data, extension, deadline.Token);
            return await RenderAsync(data, extension, deadline.Token);
        }
        catch (RequestFailure) { throw; }
        catch (Exception) when (!ct.IsCancellationRequested) { throw new RequestFailure(503); }
        finally { gate.Release(); }
    }

    private async Task ScanAsync(byte[] data, string extension, CancellationToken ct)
    {
        var file = incoming.GetBlobClient($"{Guid.NewGuid():N}.{extension}");
        using var source = new MemoryStream(data, writable: false);
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeout.CancelAfter(TimeSpan.FromSeconds(20));
        try
        {
            await file.UploadAsync(source, overwrite: false, cancellationToken: timeout.Token);
            while (!Clean((await file.GetTagsAsync(cancellationToken: timeout.Token)).Value.Tags))
                await Task.Delay(1000, timeout.Token);
        }
        finally
        {
            using var cleanup = new CancellationTokenSource(TimeSpan.FromSeconds(3));
            await file.DeleteIfExistsAsync(cancellationToken: cleanup.Token);
        }
    }

    // Consume both pipes concurrently. Native diagnostics may contain sensitive document text.
    internal static async Task<int> RunWorkerAsync(ProcessStartInfo start, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        start.UseShellExecute = false;
        start.RedirectStandardError = true;
        start.RedirectStandardOutput = true;
        using var worker = Process.Start(start) ?? throw new RequestFailure(503);
        var stdout = worker.StandardOutput.BaseStream.CopyToAsync(Stream.Null, ct);
        var stderr = worker.StandardError.BaseStream.CopyToAsync(Stream.Null, ct);
        try
        {
            await worker.WaitForExitAsync(ct);
        }
        finally
        {
            if (!worker.HasExited) worker.Kill(entireProcessTree: true);
            await worker.WaitForExitAsync(CancellationToken.None);
            await Task.WhenAll(stdout, stderr);
        }
        return worker.ExitCode;
    }

    private static async Task<byte[]> RenderAsync(byte[] data, string extension, CancellationToken ct)
    {
        var folder = Directory.CreateTempSubdirectory("hrms-");
        string Local(string name) => Path.Combine(folder.FullName, name);
        try
        {
            await File.WriteAllBytesAsync(Local("source"), data, ct);
            var start = new ProcessStartInfo("/bin/bash")
            {
                WorkingDirectory = folder.FullName,
                ArgumentList = { Path.Combine(Root, "inspect.sh"), Root, extension }
            };
            start.Environment.Clear();
            start.Environment["PATH"] = "/usr/bin:/bin";
            var code = await RunWorkerAsync(start, ct);
            if (code != 0) throw new RequestFailure(code == 22 ? 422 : 503);
            if (extension != "pdf") return await File.ReadAllBytesAsync(Local("clean"), ct);
            using var stream = new MemoryStream();
            using var writer = new BinaryWriter(stream);
            var pages = await File.ReadAllLinesAsync(Local("dimensions"), ct);
            if (pages.Length is < 1 or > 50) throw new RequestFailure(422);
            for (var i = 0; i < pages.Length; i++)
            {
                var dimensions = pages[i].Split(' ');
                foreach (var index in new[] { 0, 1 })
                {
                    if (!int.TryParse(dimensions[index], out var size) || size is < 1 or > 2048)
                        throw new RequestFailure(422);
                    writer.Write(size);
                }
                var image = await File.ReadAllBytesAsync(Local($"page-{i + 1}.jpg"), ct);
                if (stream.Length + image.Length > DocumentService.Limit) throw new RequestFailure(422);
                writer.Write(image.Length);
                writer.Write(image);
            }
            return SafePages.Render(stream.ToArray(), true);
        }
        finally { folder.Delete(recursive: true); }
    }
}
