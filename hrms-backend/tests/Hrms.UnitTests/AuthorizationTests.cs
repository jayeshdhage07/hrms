using Hrms.Application;
using Hrms.Domain;

namespace Hrms.UnitTests;

public sealed class AuthorizationTests
{
    [Theory]
    [InlineData("Own", false)]
    [InlineData("Team", false)]
    [InlineData("All", true)]
    public void Management_requires_explicit_all_scope(string scope, bool allowed)
    {
        var profile = new Profile(1, "test@example.invalid", 1, ["SuperAdmin"], [new Grant(Permissions.Users, scope)]);
        Assert.Equal(allowed, profile.CanManage(Permissions.Users));
        Assert.False(profile.CanManage(Permissions.Roles));
    }

    [Theory]
    [InlineData(14, false)]
    [InlineData(15, true)]
    [InlineData(128, true)]
    [InlineData(129, false)]
    public void Account_password_bounds(int length, bool allowed) =>
        Assert.Equal(allowed, AccountValidator.ValidPassword(new string('x', length)));

    [Fact]
    public void Own_and_team_are_independent_and_duplicate_grants_are_invalid()
    {
        var validator = new GrantValidator();
        var own = new Grant("Exit.Read", "Own");
        Assert.True(validator.Validate(new PermissionAssignment([own, own with { DataScope = "Team" }], new byte[8])).IsValid);
        Assert.False(validator.Validate(new PermissionAssignment([own, own], new byte[8])).IsValid);
    }
}
