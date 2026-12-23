using Dapper;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Employees;
using Hrms.Application.Features.EmploymentHistory;

namespace Hrms.Infrastructure.Persistence;

public sealed partial class SqlStore : IEmployees, IHistory
{
    public Task<Page<Employee>> List(int actor, PageOptions page, Listing filters, CancellationToken ct) =>
        ReadPage<Employee>("hr.usp_Employee_Page", actor, page, new { filters.LocationId, filters.DepartmentId,
            filters.DesignationId, filters.ManagersOnly }, ct);

    public Task<Employee> Get(int actor, int id, CancellationToken ct) =>
        db.QuerySingleAsync<Employee>(Command("hr.usp_Employee_Profile", new { ActorUserId = actor, EmployeeId = id }, ct));

    public Task<Saved> Save(int actor, int? id, EmployeeEdit edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, edit.EmployeeCode, edit.FirstName, edit.LastName,
            edit.WorkEmail, edit.EmploymentType, edit.LocationId, edit.DepartmentId, edit.DesignationId, edit.ManagerId, edit.GradeId });
        if (id.HasValue)
        {
            args.AddDynamicParams(new { EmployeeId = id, edit.RowVer, EffectiveFrom = edit.EffectiveFrom?.ToDateTime(default) });
            return Change("hr.usp_Employee_Update", args, ct);
        }
        args.AddDynamicParams(new { edit.Gender, DateOfBirth = edit.DateOfBirth?.ToDateTime(default),
            DateOfJoining = edit.DateOfJoining?.ToDateTime(default) });
        return Change("hr.usp_Employee_Create", args, ct);
    }

    public Task Delete(int actor, int id, byte[] rowVer, CancellationToken ct) =>
        db.ExecuteAsync(Command("hr.usp_Employee_Delete", new { ActorUserId = actor, EmployeeId = id, rowVer }, ct));

    public Task<Page<Assignment>> History(int actor, int employeeId, PageOptions page, CancellationToken ct) =>
        ReadPage<Assignment>("hr.usp_EmploymentHistory_Page", actor, page, new { employeeId }, ct);

    public Task<Saved> Add(int actor, int employeeId, PriorAssignment entry, CancellationToken ct) =>
        Change("hr.usp_EmploymentHistory_Create", new { ActorUserId = actor, employeeId, entry.EmploymentType,
            entry.LocationId, entry.DepartmentId, entry.DesignationId, entry.GradeId, entry.ManagerId,
            EffectiveFrom = entry.EffectiveFrom.ToDateTime(default) }, ct);
}
