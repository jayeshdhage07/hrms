using System.ComponentModel.DataAnnotations;
using FluentValidation;
using Hrms.Domain;

namespace Hrms.Application;

public sealed record LoginRequest(string Email, string Password);
public sealed record ForgotRequest(string Email);
public sealed record ResetRequest(string Token, string NewPassword);
public sealed record ChangeRequest(string CurrentPassword, string NewPassword);
public sealed record NewAccount(string Email, int? EmployeeId, string Password);
public sealed record AccountEdit([property: System.Text.Json.Serialization.JsonRequired] bool IsActive,
    [property: System.Text.Json.Serialization.JsonRequired] int? EmployeeId, byte[] RowVer);
public sealed record NewRole(string Name);
public sealed record RoleAssignment(int[] RoleIds, byte[] RowVer);
public sealed record PermissionAssignment(Grant[] Grants, byte[] RowVer);

public sealed class AccountValidator : AbstractValidator<NewAccount>
{
    public AccountValidator()
    {
        RuleFor(x => x.Email).Must(ValidEmail);
        RuleFor(x => x.Password).Must(ValidPassword);
        RuleFor(x => x.EmployeeId).GreaterThan(0);
    }

    public static bool ValidEmail(string? email) => email is { Length: > 0 and <= 256 }
        && !email.Any(char.IsWhiteSpace) && new EmailAddressAttribute().IsValid(email)
        && System.Net.Mail.MailAddress.TryCreate(email, out var address) && address.Address == email;

    public static bool ValidPassword(string? password) =>
        password is { Length: >= 15 and <= 128 } && !string.IsNullOrWhiteSpace(password);
}

public sealed class GrantValidator : AbstractValidator<PermissionAssignment>
{
    private static readonly HashSet<string> AllScopeOnly = new(StringComparer.Ordinal)
    {
        Permissions.Users, Permissions.Roles, "Privacy.Manage", WorkforcePermissions.OrgRead, WorkforcePermissions.OrgManage
    };

    public GrantValidator()
    {
        RuleFor(x => x.RowVer).Must(bytes => bytes is { Length: 8 });
        RuleFor(x => x.Grants).Must(items => items is { Length: <= 1000 } &&
            items.All(g => g is { Code.Length: > 0 and <= 100 } && DomainEnum.IsDefined<DataScope>(g.DataScope) &&
                (!AllScopeOnly.Contains(g.Code) || g.DataScope == nameof(DataScope.All)) &&
                (!g.Code.StartsWith("Employee.Read.", StringComparison.Ordinal) || g.Code == "Employee.Read." + g.DataScope))
            && items.Distinct().Count() == items.Length);
    }
}
