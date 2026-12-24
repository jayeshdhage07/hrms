using System.Diagnostics;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Security.Cryptography;
using System.Runtime.Versioning;
using System.Text;
using System.Text.RegularExpressions;
using Hrms.Application;
using Hrms.Application.Features.Documents;

namespace Hrms.Infrastructure.Documents;

public sealed class WindowsFileInspector(string quarantine) : IFileInspector
{
    private readonly SemaphoreSlim slots = new(2);
    private static readonly Regex Identifier = new(@"(?<!\d)\d{4}[ -]?\d{4}[ -]?\d{4}(?!\d)",
        RegexOptions.CultureInvariant, TimeSpan.FromSeconds(2));

    [SupportedOSPlatform("windows")]
    public void Prepare()
    {
        var folder = new DirectoryInfo(quarantine);
        if (folder.Exists && folder.Attributes.HasFlag(FileAttributes.ReparsePoint)) throw new RequestFailure(503);
        using var identity = WindowsIdentity.GetCurrent();
        var security = new DirectorySecurity();
        security.SetAccessRuleProtection(true, false);
        security.AddAccessRule(new FileSystemAccessRule(identity.User!, FileSystemRights.FullControl,
            InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit, PropagationFlags.None, AccessControlType.Allow));
        if (!folder.Exists) folder.Create(security);
        folder.SetAccessControl(security);
        foreach (var path in folder.EnumerateFiles())
        {
            if (!path.Attributes.HasFlag(FileAttributes.ReparsePoint) && path.LastWriteTimeUtc < DateTime.UtcNow.AddMinutes(-15)
                && Regex.IsMatch(path.Name, @"^[a-f0-9]{32}\.(pdf|png|jpe?g)(\.clean)?$")) path.Delete();
        }
    }

    public async Task<byte[]> Inspect(byte[] data, string extension, CancellationToken ct)
    {
        if (!OperatingSystem.IsWindows()) throw new RequestFailure(503);
        if (Identifier.IsMatch(Encoding.Latin1.GetString(data))) throw new RequestFailure(422);
        if (!await slots.WaitAsync(TimeSpan.FromSeconds(5), ct)) throw new RequestFailure(503);
        var file = Path.Combine(quarantine, $"{Guid.NewGuid():N}.{extension}");
        try
        {
            Prepare();
            await File.WriteAllBytesAsync(file, data, ct);
            string defender = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
                "Windows Defender", "MpCmdRun.exe");
            var result = await Run(defender, ["-Scan", "-ScanType", "3", "-File", file], ct);
            if (result == 2 || !File.Exists(file)) throw new RequestFailure(422);
            if (result != 0) throw new RequestFailure(503);
            var shell = Path.Combine(Environment.SystemDirectory, "WindowsPowerShell", "v1.0", "powershell.exe");
            result = await Run(shell, ["-NoProfile", "-NonInteractive", "-File",
                Path.Combine(AppContext.BaseDirectory, "Inspect-Document.ps1"), file], ct);
            if (result == 2) throw new RequestFailure(422);
            if (result != 0) throw new RequestFailure(503);
            var output = await File.ReadAllBytesAsync(file + ".clean", ct);
            try { return SafePages.Render(output, extension == "pdf"); }
            finally { CryptographicOperations.ZeroMemory(output); }
        }
        catch (Exception ex) when (ex is System.ComponentModel.Win32Exception or IOException or UnauthorizedAccessException)
        {
            throw new RequestFailure(503);
        }
        finally
        {
            slots.Release();
            try { File.Delete(file); }
            finally { File.Delete(file + ".clean"); }
        }
    }

    private static async Task<int> Run(string executable, string[] args, CancellationToken ct)
    {
        var start = new ProcessStartInfo(executable) { UseShellExecute = false, CreateNoWindow = true,
            RedirectStandardOutput = true, RedirectStandardError = true };
        foreach (var arg in args) start.ArgumentList.Add(arg);
        using var process = Process.Start(start) ?? throw new RequestFailure(503);
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeout.CancelAfter(TimeSpan.FromMinutes(2));
        try
        {
            await Task.WhenAll(process.WaitForExitAsync(timeout.Token),
                process.StandardOutput.BaseStream.CopyToAsync(Stream.Null, timeout.Token),
                process.StandardError.BaseStream.CopyToAsync(Stream.Null, timeout.Token));
            return process.ExitCode;
        }
        catch (OperationCanceledException)
        {
            if (!process.HasExited) process.Kill(true);
            ct.ThrowIfCancellationRequested();
            throw new RequestFailure(503);
        }
    }
}
