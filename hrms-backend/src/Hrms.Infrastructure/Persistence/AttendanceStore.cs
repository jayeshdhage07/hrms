using Dapper;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Time;

namespace Hrms.Infrastructure.Persistence;

public sealed partial class SqlStore : ITimeStore
{
    public Task<Page<DayRow>> AttendanceDays(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<DayRow>("att.usp_Day_Page", actor, query, ct);

    public Task<Page<PunchRow>> AttendancePunches(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<PunchRow>("att.usp_Punch_Page", actor, query, ct);

    public Task<Page<CorrectionRow>> AttendanceRequests(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<CorrectionRow>("att.usp_Regularization_Page", actor, query, ct);

    public Task<Page<CorrectionRow>> AttendanceInbox(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<CorrectionRow>("att.usp_Regularization_Inbox", actor, query, ct);

    public Task<Page<LockRow>> AttendanceLocks(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<LockRow>("att.usp_Period_Page", actor, query, ct);

    public Task AttendanceCorrect(int actor, CorrectionEdit edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, WorkDate = edit.WorkDate.ToDateTime(default), InUtc = TimeRules.Utc(edit.InLocal), OutUtc = TimeRules.Utc(edit.OutLocal), edit.Reason });
        return db.ExecuteAsync(Command("att.usp_Regularization_Request", args, ct));
    }

    public Task<Saved> AttendanceLock(int actor, PeriodEdit edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, Month = edit.Month.ToDateTime(default) });
        return Change("att.usp_Period_Lock", args, ct);
    }

    public Task AttendanceUnlock(int actor, int id, UnlockEdit edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, Id = id, edit.RowVer, edit.Reason });
        return db.ExecuteAsync(Command("att.usp_Period_Unlock", args, ct));
    }

    public Task AttendanceApprove(int actor, int id, TimeVersion edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, Id = id, edit.RowVer, Action = "Approved" });
        return db.ExecuteAsync(Command("att.usp_Regularization_Decide", args, ct));
    }

    public Task AttendanceReject(int actor, int id, TimeVersion edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, Id = id, edit.RowVer, Action = "Rejected" });
        return db.ExecuteAsync(Command("att.usp_Regularization_Decide", args, ct));
    }

    public Task Punch(int actor, bool arrival, CancellationToken ct) =>
        db.ExecuteAsync(Command("att.usp_Punch_Web", new { ActorUserId = actor, Direction = arrival ? "IN" : "OUT" }, ct));

    public async Task<ImportLine[]> Import(int actor, IReadOnlyList<DevicePunch> rows, bool commit, CancellationToken ct) =>
        (await db.QueryAsync<ImportLine>(Command("att.usp_Punch_Import",
            new { ActorUserId = actor, Rows = System.Text.Json.JsonSerializer.Serialize(rows), commit }, ct))).ToArray();

    private async Task<Page<T>> TimePage<T>(string procedure, int actor, TimeQuery query, CancellationToken ct)
    {
        var args = new { ActorUserId = actor, query.PageNumber, query.PageSize, query.Search,
            Month = query.Month?.ToDateTime(default) };
        var parameters = new DynamicParameters(args);
        if (procedure == "lv.usp_Calendar_Page") parameters.Add("Day", query.Day?.ToDateTime(default));
        await using var reader = await db.QueryMultipleAsync(Command(procedure, parameters, ct));
        return new(await reader.ReadSingleAsync<int>(), (await reader.ReadAsync<T>()).ToArray());
    }
}
