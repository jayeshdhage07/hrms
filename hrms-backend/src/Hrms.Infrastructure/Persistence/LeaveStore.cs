using Dapper;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Time;

namespace Hrms.Infrastructure.Persistence;

public sealed partial class SqlStore : ITimeStore
{
    public Task<Page<CalendarCount>> CalendarSummary(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<CalendarCount>("lv.usp_Calendar_Summary", actor, query, ct);

    public Task<Page<TypeRow>> LeaveTypes(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<TypeRow>("lv.usp_Type_Page", actor, query, ct);

    public Task<Page<PolicyRow>> LeavePolicies(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<PolicyRow>("lv.usp_Policy_Page", actor, query, ct);

    public Task<Page<LedgerRow>> LeaveLedger(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<LedgerRow>("lv.usp_Ledger_Page", actor, query, ct);

    public Task<Page<BalanceRow>> LeaveBalances(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<BalanceRow>("lv.usp_Balance_Page", actor, query, ct);

    public Task<Page<LeaveRow>> LeaveRequests(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<LeaveRow>("lv.usp_Request_Page", actor, query, ct);

    public Task<Page<LeaveRow>> LeaveInbox(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<LeaveRow>("lv.usp_Request_Inbox", actor, query, ct);

    public Task<Page<TeamRow>> LeaveCalendar(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<TeamRow>("lv.usp_Calendar_Page", actor, query, ct);

    public Task<Saved> LeaveType(int actor, int? id, TypeEdit edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, edit.Code, edit.Name, edit.IsPaid, edit.IsActive });
        if (id.HasValue) args.AddDynamicParams(new { Id = id, edit.RowVer });
        return Change("lv.usp_Type_Save", args, ct);
    }

    public Task<Saved> LeavePolicy(int actor, PolicyEdit edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, edit.LocationId, edit.LeaveTypeId, EffectiveFrom = edit.EffectiveFrom.ToDateTime(default), EffectiveTo = edit.EffectiveTo?.ToDateTime(default), edit.YearStartMonth, edit.Frequency, edit.AnnualDays, edit.Prorate, edit.EligibilityDays, edit.CarryLimit, edit.AllowHalf, edit.Sandwich, edit.NegativeLimit, edit.MinDays, edit.MaxDays });
        return Change("lv.usp_Policy_Create", args, ct);
    }

    public Task LeaveClose(int actor, int id, CloseEdit edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, Id = id, edit.RowVer, EffectiveTo = edit.EffectiveTo.ToDateTime(default) });
        return db.ExecuteAsync(Command("lv.usp_Policy_Close", args, ct));
    }

    public Task<int> LeaveAccrue(int actor, PeriodEdit edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, Month = edit.Month.ToDateTime(default) });
        return db.QuerySingleAsync<int>(Command("lv.usp_Ledger_Accrue", args, ct));
    }

    public Task LeaveAdjust(int actor, AdjustmentEdit edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, edit.EmployeeId, edit.LeaveTypeId, EntryDate = edit.EntryDate.ToDateTime(default), edit.Amount, edit.Reason });
        return db.ExecuteAsync(Command("lv.usp_Ledger_Adjust", args, ct));
    }

    public Task<Saved> LeaveApply(int actor, LeaveEdit edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, edit.LeaveTypeId, FromDate = edit.FromDate.ToDateTime(default), ToDate = edit.ToDate.ToDateTime(default), edit.Portion, edit.Reason });
        return Change("lv.usp_Request_Apply", args, ct);
    }

    public Task LeaveApprove(int actor, int id, TimeVersion edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, Id = id, edit.RowVer, Action = "Approved" });
        return db.ExecuteAsync(Command("lv.usp_Request_Decide", args, ct));
    }

    public Task LeaveReject(int actor, int id, TimeVersion edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, Id = id, edit.RowVer, Action = "Rejected" });
        return db.ExecuteAsync(Command("lv.usp_Request_Decide", args, ct));
    }

    public Task LeaveCancel(int actor, int id, TimeVersion edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, Id = id, edit.RowVer, Action = "Cancelled" });
        return db.ExecuteAsync(Command("lv.usp_Request_Decide", args, ct));
    }
}
