namespace Hrms.Domain;

public enum Master { Location, Department, Designation }

public static class WorkforcePermissions
{
    public const string Directory = "Directory";
    public const string OrgRead = "Org.Read";
    public const string OrgManage = "Org.Manage";
    public const string EmployeeWrite = "Employee.Write";
    public const string IdentityRead = "Identity.Read";
    public const string IdentityManage = "Identity.Manage";
    public const string HistoryRead = "History.Read";
    public const string DocumentRead = "Document.Read";
    public const string DocumentManage = "Document.Manage";

    public static IEnumerable<string> Policies(Profile profile)
    {
        foreach (var grant in profile.Grants)
        {
            if (grant.Code == "Employee.Read." + grant.DataScope) yield return Directory;
            if (grant.Code is OrgRead or OrgManage && grant.DataScope != nameof(DataScope.All)) continue;
            yield return grant.Code;
            if (grant.Code == EmployeeWrite && grant.DataScope == nameof(DataScope.All)) yield return "Employee.Create";
        }
    }
}
