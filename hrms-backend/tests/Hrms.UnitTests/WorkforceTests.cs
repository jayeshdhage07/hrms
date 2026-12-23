using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Domain;
using System.Security.Cryptography;
using System.Text;

namespace Hrms.UnitTests;

public sealed class WorkforceTests
{
    [Fact]
    public void Ciphertext_is_random_and_bound_to_key_version_employee_and_field()
    {
        using var key = new DataKey("v1", RandomNumberGenerator.GetBytes(32));
        var data = Encoding.UTF8.GetBytes("12345678");
        var a = Envelope.Seal(key, 1, "bank", data);
        Assert.NotEqual(a, Envelope.Seal(key, 1, "bank", data));
        Assert.Equal("••••5678", Envelope.Mask(key, 1, "bank", a));
        Assert.Throws<RequestFailure>(() => Envelope.Open(key, 2, "bank", a));
        Assert.Throws<RequestFailure>(() => Envelope.Open(key, 1, "pan", a));
        Assert.Throws<RequestFailure>(() => Envelope.Open(key with { Version = "v2" }, 1, "bank", a));
        a[^1] ^= 1;
        Assert.Throws<RequestFailure>(() => Envelope.Open(key, 1, "bank", a));
    }

    [Theory]
    [InlineData(0, 20, "Name")]
    [InlineData(1, 101, "Name")]
    [InlineData(1, 5, "Unknown")]
    public void Invalid_paging_or_sort_is_rejected(int page, int size, string sort)
    {
        var options = new Listing { PageNumber = page, PageSize = size, Sort = sort };
        Assert.Throws<RequestFailure>(() => options.Validate("Name"));
    }

    [Fact]
    public void Scoped_write_does_not_confer_global_create()
    {
        var profile = new Profile(1, "test@example.invalid", 2, [],
            [new("Employee.Write", "Team"), new("Employee.Read.Own", "Own")]);
        Assert.Contains("Directory", WorkforcePermissions.Policies(profile));
        Assert.DoesNotContain("Employee.Create", WorkforcePermissions.Policies(profile));
    }
}
