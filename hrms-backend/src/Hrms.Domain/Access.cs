namespace Hrms.Domain;

public static class Permissions
{
    public const string Users = "User.Manage";
    public const string Roles = "Role.Manage";
}

public sealed record Grant(string Code, string DataScope);
public sealed record Membership(int RoleId, string Name);
public sealed record Account(int UserId, string Email, int? EmployeeId, bool IsActive, byte[] RowVer, Membership[] Memberships);
public sealed record Role(int RoleId, string Name, byte[] RowVer, Grant[] Grants);
public sealed record Permission(int PermissionId, string Code);
public sealed record Profile(int UserId, string Email, int? EmployeeId, string[] Roles, Grant[] Grants)
{
    public bool CanManage(string code) => Grants.Contains(new Grant(code, nameof(DataScope.All)));
}
