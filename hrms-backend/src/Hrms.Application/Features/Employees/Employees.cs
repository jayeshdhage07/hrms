using FluentValidation;
using Hrms.Domain;

namespace Hrms.Application.Features.Employees;

public sealed record Employee(int EmployeeId, string EmployeeCode, string FirstName, string LastName,
    string WorkEmail, DateTime DateOfJoining, DateTime? DateOfExit, string EmploymentType,
    int LocationId, string LocationName, int DepartmentId, string DepartmentName, int DesignationId,
    string DesignationName, int? ManagerId, string? ManagerName, int? GradeId, byte[] RowVer);

public sealed record EmployeeEdit(string EmployeeCode, string FirstName, string LastName, string WorkEmail,
    string EmploymentType, int LocationId, int DepartmentId, int DesignationId, int? ManagerId, int? GradeId,
    DateOnly? EffectiveFrom, byte[]? RowVer, DateOnly? DateOfJoining, DateOnly? DateOfBirth, string? Gender);

public sealed class EmployeeValidator : AbstractValidator<EmployeeEdit>
{
    public EmployeeValidator(int? id)
    {
        RuleFor(x => x.EmployeeCode).NotEmpty().MaximumLength(20);
        RuleFor(x => x.FirstName).NotEmpty().MaximumLength(100);
        RuleFor(x => x.LastName).NotEmpty().MaximumLength(100);
        RuleFor(x => x.WorkEmail).Must(AccountValidator.ValidEmail);
        RuleFor(x => x.EmploymentType).Must(Validation.EmploymentType);
        RuleFor(x => x.LocationId).GreaterThan(0);
        RuleFor(x => x.DepartmentId).GreaterThan(0);
        RuleFor(x => x.DesignationId).GreaterThan(0);
        RuleFor(x => x.ManagerId).GreaterThan(0);
        RuleFor(x => x.GradeId).GreaterThan(0);
        if (id.HasValue)
        {
            RuleFor(x => x.ManagerId).NotEqual(id);
            RuleFor(x => x.RowVer).Must(v => v is { Length: 8 });
            // Protected details have their own permission and audited endpoint.
            RuleFor(x => x.Gender).Null();
            RuleFor(x => x.DateOfBirth).Null();
            RuleFor(x => x.DateOfJoining).Null();
        }
        else
        {
            RuleFor(x => x.Gender).Must(DomainEnum.IsDefined<Gender>);
            RuleFor(x => x).Must(x => x.DateOfBirth < x.DateOfJoining);
        }
    }
}

public interface IEmployees
{
    Task<Page<Employee>> List(int actor, PageOptions page, Listing filters, CancellationToken ct);
    Task<Employee> Get(int actor, int id, CancellationToken ct);
    Task<Saved> Save(int actor, int? id, EmployeeEdit edit, CancellationToken ct);
    Task Delete(int actor, int id, byte[] rowVer, CancellationToken ct);
}

public sealed class EmployeeService(IEmployees store)
{
    public Task<Page<Employee>> List(int actor, Listing query, CancellationToken ct) =>
        store.List(actor, query.Validate("EmployeeCode", "Name", "DepartmentName", "LocationName",
            "DesignationName", "DateOfJoining"), query, ct);

    public Task<Employee> Get(int actor, int id, CancellationToken ct) => store.Get(actor, id, ct);

    public Task<Saved> Save(int actor, int? id, EmployeeEdit edit, CancellationToken ct)
    {
        new EmployeeValidator(id).Check(edit);
        return store.Save(actor, id, edit, ct);
    }

    public Task Delete(int actor, int id, byte[] rowVer, CancellationToken ct)
    {
        Validation.Version(rowVer);
        return store.Delete(actor, id, rowVer, ct);
    }
}
