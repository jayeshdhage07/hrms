using System.Diagnostics;
using Hrms.Application;
using Hrms.Infrastructure.Documents;

namespace Hrms.IntegrationTests;

public sealed class CloudTests
{
    [Fact]
    public async Task Worker_drains_both_full_pipes_and_preserves_exit_code()
    {
        var start = OperatingSystem.IsWindows()
            ? new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "WindowsPowerShell", "v1.0", "powershell.exe"))
            {
                ArgumentList = { "-NoProfile", "-NonInteractive", "-Command",
                    "$s = 'x' * 8192; for ($i = 0; $i -lt 128; $i++) { [Console]::Error.Write($s); [Console]::Out.Write($s) }; exit 22" }
            }
            : new ProcessStartInfo("/bin/bash")
            {
                ArgumentList = { "-c", "head -c 1048576 /dev/zero >&2; head -c 1048576 /dev/zero; exit 22" }
            };
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(15));
        Assert.Equal(22, await AzureFileInspector.RunWorkerAsync(start, timeout.Token));
    }

    [Fact]
    public async Task Worker_timeout_terminates_the_child()
    {
        var start = OperatingSystem.IsWindows()
            ? new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, "WindowsPowerShell", "v1.0", "powershell.exe"))
              { ArgumentList = { "-NoProfile", "-NonInteractive", "-Command", "Start-Sleep -Seconds 45" } }
            : new ProcessStartInfo("/bin/sleep") { ArgumentList = { "45" } };
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(1));
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() =>
            AzureFileInspector.RunWorkerAsync(start, timeout.Token).WaitAsync(TimeSpan.FromSeconds(10)));
    }

    private const string Tag = "Malware Scanning scan result";

    [Fact]
    public void FileWaitsForDefenderEvenWhenUnrelatedTagsArePresent()
    {
        Assert.False(AzureFileInspector.Clean(new Dictionary<string, string> { ["result"] = "No threats found" }));
        Assert.True(AzureFileInspector.Clean(new Dictionary<string, string> { [Tag] = "No threats found" }));
        Assert.Throws<RequestFailure>(() => AzureFileInspector.Clean(new Dictionary<string, string>
            { [Tag] = "No threats found", ["Malware Scanning Scan Result"] = "Malicious" }));
    }

    [Theory]
    [InlineData("Malicious", 422)]
    [InlineData("Error", 503)]
    [InlineData("Not scanned", 503)]
    [InlineData("", 503)]
    [InlineData("No threats found ", 503)]
    public void OtherScanOutcomesFailClosed(string result, int status)
    {
        var failure = Assert.Throws<RequestFailure>(() =>
            AzureFileInspector.Clean(new Dictionary<string, string> { [Tag] = result }));
        Assert.Equal(status, failure.Status);
    }

    [Theory]
    [InlineData("ID 1234 5678 9012 end", 422)]
    [InlineData("ID 1234-5678-9012 end", 422)]
    [InlineData("Ref 1234567890123 end", 503)]
    public async Task Azure_inspector_applies_digit_boundaries_before_scan(string text, int expectedStatus)
    {
        var inspector = new AzureFileInspector(null!);
        var failure = await Assert.ThrowsAsync<RequestFailure>(() =>
            inspector.Inspect(System.Text.Encoding.Latin1.GetBytes(text), "pdf", CancellationToken.None));
        Assert.Equal(expectedStatus, failure.Status);
    }
}
