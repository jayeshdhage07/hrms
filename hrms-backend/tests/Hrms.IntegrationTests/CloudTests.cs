using Hrms.Application;
using Hrms.Infrastructure.Documents;

namespace Hrms.IntegrationTests;

public sealed class CloudTests
{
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
}
