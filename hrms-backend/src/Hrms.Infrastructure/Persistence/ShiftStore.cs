using Dapper;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Time;

namespace Hrms.Infrastructure.Persistence;

public sealed partial class SqlStore : ITimeStore
{
    public Task<Page<ShiftRow>> ShiftShifts(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<ShiftRow>("org.usp_Shift_Page", actor, query, ct);

    public Task<Page<AssignmentRow>> ShiftAssignments(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<AssignmentRow>("org.usp_ShiftAssignment_Page", actor, query, ct);

    public Task<Saved> ShiftShift(int actor, int? id, ShiftEdit edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, edit.Code, edit.Name, edit.StartTime, edit.EndTime, edit.EndsNextDay, edit.WeeklyOffMask, edit.IsActive });
        if (id.HasValue) args.AddDynamicParams(new { ShiftId = id, edit.RowVer });
        return Change(id.HasValue ? "org.usp_Shift_Update" : "org.usp_Shift_Create", args, ct);
    }

    public Task<Saved> ShiftAssignment(int actor, int? id, AssignmentEdit edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, edit.EmployeeId, edit.ShiftId, EffectiveFrom = edit.EffectiveFrom.ToDateTime(default), EffectiveTo = edit.EffectiveTo?.ToDateTime(default), edit.IsActive });
        if (id.HasValue) args.AddDynamicParams(new { ShiftAssignmentId = id, edit.RowVer });
        return Change(id.HasValue ? "org.usp_ShiftAssignment_Update" : "org.usp_ShiftAssignment_Create", args, ct);
    }
}
