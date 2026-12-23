namespace Hrms.Application.Features.EmploymentHistory;

public sealed record Assignment(int EmploymentHistoryId, int EmployeeId, int LocationId, string LocationName,
    int DepartmentId, string DepartmentName, int DesignationId, string DesignationName, int? ManagerId,
    string? ManagerName, int? GradeId, string EmploymentType, DateTime EffectiveFrom, byte[] RowVer);

public sealed record PriorAssignment(DateOnly EffectiveFrom, string EmploymentType, int LocationId,
    int DepartmentId, int DesignationId, int? ManagerId, int? GradeId);

public interface IHistory
{
    Task<Page<Assignment>> History(int actor, int employeeId, PageOptions page, CancellationToken ct);
    Task<Saved> Add(int actor, int employeeId, PriorAssignment entry, CancellationToken ct);
}

public sealed class HistoryService(IHistory store)
{
    public Task<Page<Assignment>> List(int actor, int employeeId, Listing query, CancellationToken ct) =>
        store.History(actor, employeeId, query.Validate("EffectiveFrom", "DepartmentName", "DesignationName", "LocationName"), ct);

    public Task<Saved> Add(int actor, int employeeId, PriorAssignment entry, CancellationToken ct)
    {
        if (!Validation.EmploymentType(entry.EmploymentType) || entry.LocationId <= 0 || entry.DepartmentId <= 0 ||
            entry.DesignationId <= 0 || entry.ManagerId == employeeId || entry.ManagerId <= 0 || entry.GradeId <= 0 ||
            entry.EffectiveFrom == default) throw new RequestFailure(400);
        return store.Add(actor, employeeId, entry, ct);
    }
}
