using System.Xml.Linq;

namespace Hrms.UnitTests;

public sealed class ProjectBoundaryTests
{
    [Theory]
    [InlineData("Domain")]
    [InlineData("Application", "Domain")]
    [InlineData("Infrastructure", "Application")]
    [InlineData("Api", "Application", "Infrastructure")]
    public void Production_dependencies_point_inward(string project, params string[] allowed)
    {
        var root = new DirectoryInfo(AppContext.BaseDirectory);
        while (root is not null && !File.Exists(Path.Combine(root.FullName, "Hrms.sln")))
        {
            root = root.Parent;
        }

        Assert.NotNull(root);
        var file = Path.Combine(root.FullName, "src", $"Hrms.{project}", $"Hrms.{project}.csproj");
        var references = XDocument.Load(file).Descendants("ProjectReference")
            .Select(reference => reference.Attribute("Include")!.Value.Replace('\\', '/'))
            .Select(Path.GetFileNameWithoutExtension)
            .Order();

        Assert.Equal(allowed.Select(name => $"Hrms.{name}").Order(), references);
    }
}
