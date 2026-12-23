namespace Hrms.Application.Features.Time;

public sealed class TimeQuery
{
    public DateOnly? Day { get; init; }
    public DateOnly? Month { get; init; }
    public int PageNumber { get; init; } = 1;
    public int PageSize { get; init; } = 20;
    public string? Search { get; init; }

    public TimeQuery Checked(bool monthly)
    {
        if (monthly && Month is not { Day: 1 } || Search?.Length > 100 || PageSize is < 1 or > 100 || PageNumber < 1)
            throw new RequestFailure(400);
        return this;
    }
}

public sealed record ShiftRow(int Id, string Code, string Name, TimeSpan StartTime, TimeSpan EndTime, bool EndsNextDay, byte? WeeklyOffMask, bool IsActive, byte[] RowVer);
public sealed record AssignmentRow(int Id, int EmployeeId, string EmployeeCode, int ShiftId, string Name, DateTime EffectiveFrom, DateTime? EffectiveTo, bool IsActive, byte[] RowVer);
public sealed record ShiftEdit(string Code, string Name, TimeSpan StartTime, TimeSpan EndTime, bool EndsNextDay, byte? WeeklyOffMask, bool IsActive, byte[]? RowVer = null);
public sealed record AssignmentEdit(int EmployeeId, int ShiftId, DateOnly EffectiveFrom, DateOnly? EffectiveTo, bool IsActive, byte[]? RowVer = null);
public sealed record CalendarRow(int Id, int LocationId, string LocationName, string Name, DateTime EffectiveFrom, DateTime? EffectiveTo, bool IsActive, byte[] RowVer);
public sealed record HolidayRow(int Id, int HolidayCalendarId, string LocationName, DateTime HolidayDate, string Name, bool IsActive, byte[] RowVer);
public sealed record CalendarEdit(int LocationId, string Name, DateOnly EffectiveFrom, DateOnly? EffectiveTo, bool IsActive, byte[]? RowVer = null);
public sealed record HolidayEdit(int HolidayCalendarId, DateOnly HolidayDate, string Name, bool IsActive, byte[]? RowVer = null);
public sealed record DayRow(int EmployeeId, string EmployeeCode, DateTime WorkDate, string? ShiftName, DateTime? InUtc, DateTime? OutUtc, int WorkedMinutes, decimal LeaveDays, string Status, bool IsLocked);
public sealed record PunchRow(int Id, string EmployeeCode, DateTime WorkDate, DateTime AtUtc, string Direction, string Source, string? DeviceId);
public sealed record CorrectionRow(int Id, int EmployeeId, string EmployeeCode, DateTime WorkDate, DateTime InUtc, DateTime OutUtc, string Status, string Reason, byte[] RowVer);
public sealed record LockRow(int Id, DateTime MonthStart, bool IsLocked, bool PayrollUsed, string? UnlockReason, byte[] RowVer);
public sealed record CorrectionEdit(DateOnly WorkDate, DateTime InLocal, DateTime OutLocal, string Reason);
public sealed record PeriodEdit(DateOnly Month);
public sealed record UnlockEdit(byte[] RowVer, string Reason);
public sealed record TimeVersion(byte[] RowVer);
public sealed record TypeRow(int Id, string Code, string Name, bool IsPaid, bool IsActive, byte[] RowVer);
public sealed record PolicyRow(int Id, int LocationId, string LocationName, int LeaveTypeId, string Name, DateTime EffectiveFrom, DateTime? EffectiveTo, int YearStartMonth, string Frequency, decimal AnnualDays, bool Prorate, int EligibilityDays, decimal CarryLimit, bool AllowHalf, bool Sandwich, decimal NegativeLimit, decimal MinDays, decimal MaxDays, byte[] RowVer);
public sealed record LedgerRow(int Id, string EmployeeCode, string Name, DateTime EntryDate, string Kind, decimal Amount, int? LeaveRequestId, string? Reason);
public sealed record BalanceRow(int EmployeeId, string EmployeeCode, int LeaveTypeId, string Name, decimal Balance, decimal Available);
public sealed record LeaveRow(int Id, int EmployeeId, string EmployeeCode, string Name, DateTime FromDate, DateTime ToDate, string Portion, decimal Units, string Status, string Reason, byte[] RowVer);
public sealed record TeamRow(int EmployeeId, string EmployeeCode, string FirstName, string LastName, DateTime WorkDate, bool IsHoliday, bool? IsOff, bool Morning, bool Afternoon);
public sealed record TypeEdit(string Code, string Name, bool IsPaid, bool IsActive, byte[]? RowVer = null);
public sealed record PolicyEdit(int LocationId, int LeaveTypeId, DateOnly EffectiveFrom, DateOnly? EffectiveTo, int YearStartMonth, string Frequency, decimal AnnualDays, bool Prorate, int EligibilityDays, decimal CarryLimit, bool AllowHalf, bool Sandwich, decimal NegativeLimit, decimal MinDays, decimal MaxDays);
public sealed record CloseEdit(byte[] RowVer, DateOnly EffectiveTo);
public sealed record AdjustmentEdit(int EmployeeId, int LeaveTypeId, DateOnly EntryDate, decimal Amount, string Reason);
public sealed record LeaveEdit(int LeaveTypeId, DateOnly FromDate, DateOnly ToDate, string Portion, string Reason);

public sealed record CalendarCount(DateTime WorkDate, int People, int OnLeave, int Holidays, int WeeklyOffs);

public interface ITimeStore
{
    Task<Page<CalendarCount>> CalendarSummary(int actor, TimeQuery query, CancellationToken ct);
    Task<Page<ShiftRow>> ShiftShifts(int actor, TimeQuery query, CancellationToken ct);
    Task<Page<AssignmentRow>> ShiftAssignments(int actor, TimeQuery query, CancellationToken ct);
    Task<Saved> ShiftShift(int actor, int? id, ShiftEdit edit, CancellationToken ct);
    Task<Saved> ShiftAssignment(int actor, int? id, AssignmentEdit edit, CancellationToken ct);
    Task<Page<CalendarRow>> HolidayCalendars(int actor, TimeQuery query, CancellationToken ct);
    Task<Page<HolidayRow>> HolidayHolidays(int actor, TimeQuery query, CancellationToken ct);
    Task<Saved> HolidayCalendar(int actor, int? id, CalendarEdit edit, CancellationToken ct);
    Task<Saved> HolidayHoliday(int actor, int? id, HolidayEdit edit, CancellationToken ct);
    Task<Page<DayRow>> AttendanceDays(int actor, TimeQuery query, CancellationToken ct);
    Task<Page<PunchRow>> AttendancePunches(int actor, TimeQuery query, CancellationToken ct);
    Task<Page<CorrectionRow>> AttendanceRequests(int actor, TimeQuery query, CancellationToken ct);
    Task<Page<CorrectionRow>> AttendanceInbox(int actor, TimeQuery query, CancellationToken ct);
    Task<Page<LockRow>> AttendanceLocks(int actor, TimeQuery query, CancellationToken ct);
    Task AttendanceCorrect(int actor, CorrectionEdit edit, CancellationToken ct);
    Task<Saved> AttendanceLock(int actor, PeriodEdit edit, CancellationToken ct);
    Task AttendanceUnlock(int actor, int id, UnlockEdit edit, CancellationToken ct);
    Task AttendanceApprove(int actor, int id, TimeVersion edit, CancellationToken ct);
    Task AttendanceReject(int actor, int id, TimeVersion edit, CancellationToken ct);
    Task Punch(int actor, bool arrival, CancellationToken ct);
    Task<ImportLine[]> Import(int actor, IReadOnlyList<DevicePunch> rows, bool commit, CancellationToken ct);
    Task<Page<TypeRow>> LeaveTypes(int actor, TimeQuery query, CancellationToken ct);
    Task<Page<PolicyRow>> LeavePolicies(int actor, TimeQuery query, CancellationToken ct);
    Task<Page<LedgerRow>> LeaveLedger(int actor, TimeQuery query, CancellationToken ct);
    Task<Page<BalanceRow>> LeaveBalances(int actor, TimeQuery query, CancellationToken ct);
    Task<Page<LeaveRow>> LeaveRequests(int actor, TimeQuery query, CancellationToken ct);
    Task<Page<LeaveRow>> LeaveInbox(int actor, TimeQuery query, CancellationToken ct);
    Task<Page<TeamRow>> LeaveCalendar(int actor, TimeQuery query, CancellationToken ct);
    Task<Saved> LeaveType(int actor, int? id, TypeEdit edit, CancellationToken ct);
    Task<Saved> LeavePolicy(int actor, PolicyEdit edit, CancellationToken ct);
    Task LeaveClose(int actor, int id, CloseEdit edit, CancellationToken ct);
    Task<int> LeaveAccrue(int actor, PeriodEdit edit, CancellationToken ct);
    Task LeaveAdjust(int actor, AdjustmentEdit edit, CancellationToken ct);
    Task<Saved> LeaveApply(int actor, LeaveEdit edit, CancellationToken ct);
    Task LeaveApprove(int actor, int id, TimeVersion edit, CancellationToken ct);
    Task LeaveReject(int actor, int id, TimeVersion edit, CancellationToken ct);
    Task LeaveCancel(int actor, int id, TimeVersion edit, CancellationToken ct);
}
