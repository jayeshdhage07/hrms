using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Time;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Hrms.Api.Controllers;

[ApiController, Route("api/v1")]
public sealed class AttendanceController(ITimeStore store, CurrentUser current) : ControllerBase
{
    [HttpGet("attendance/days"), Authorize(Policy = "Attendance.Read")]
    public Task<Page<DayRow>> Days([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.AttendanceDays(current.Id, query.Checked(true), ct);

    [HttpGet("attendance/punches"), Authorize(Policy = "Attendance.Read")]
    public Task<Page<PunchRow>> Punches([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.AttendancePunches(current.Id, query.Checked(true), ct);

    [HttpGet("attendance/regularisations"), Authorize(Policy = "Attendance.Read")]
    public Task<Page<CorrectionRow>> Requests([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.AttendanceRequests(current.Id, query.Checked(false), ct);

    [HttpGet("attendance/approvals"), Authorize(Policy = "Attendance.Approve")]
    public Task<Page<CorrectionRow>> Inbox([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.AttendanceInbox(current.Id, query.Checked(false), ct);

    [HttpGet("attendance/locks"), Authorize(Policy = "Attendance.Manage")]
    public Task<Page<LockRow>> Locks([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.AttendanceLocks(current.Id, query.Checked(false), ct);

    [HttpPost("attendance/regularisations"), Authorize(Policy = "Attendance.Request")]
    public async Task<IActionResult> Correct(CorrectionEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit);
        await store.AttendanceCorrect(current.Id, edit, ct);
        return NoContent();
    }

    [HttpPost("attendance/locks"), Authorize(Policy = "Attendance.Manage")]
    public async Task<IActionResult> Lock(PeriodEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit);
        var result = await store.AttendanceLock(current.Id, edit, ct);
        return StatusCode(201, result);
    }

    [HttpPost("attendance/locks/{id:int:min(1)}/unlock"), Authorize(Policy = "Attendance.Manage")]
    public async Task<IActionResult> Unlock(int id, UnlockEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit);
        await store.AttendanceUnlock(current.Id, id, edit, ct);
        return NoContent();
    }

    [HttpPost("attendance/regularisations/{id:int:min(1)}/approve"), Authorize(Policy = "Attendance.Approve")]
    public async Task<IActionResult> Approve(int id, TimeVersion edit, CancellationToken ct)
    {
        TimeRules.Check(edit);
        await store.AttendanceApprove(current.Id, id, edit, ct);
        return NoContent();
    }

    [HttpPost("attendance/regularisations/{id:int:min(1)}/reject"), Authorize(Policy = "Attendance.Approve")]
    public async Task<IActionResult> Reject(int id, TimeVersion edit, CancellationToken ct)
    {
        TimeRules.Check(edit);
        await store.AttendanceReject(current.Id, id, edit, ct);
        return NoContent();
    }

    [HttpPost("attendance/check-in"), Authorize(Policy = "Attendance.Punch")]
    public async Task<IActionResult> CheckIn(CancellationToken ct)
    {
        await store.Punch(current.Id, true, ct);
        return NoContent();
    }

    [HttpPost("attendance/check-out"), Authorize(Policy = "Attendance.Punch")]
    public async Task<IActionResult> CheckOut(CancellationToken ct)
    {
        await store.Punch(current.Id, false, ct);
        return NoContent();
    }

    [HttpPost("attendance/imports"), Authorize(Policy = "Attendance.Manage"), RequestSizeLimit(524288)]
    public async Task<ImportResult> Import(ImportEdit edit, CancellationToken ct)
    {
        var parsed = BiometricCsv.Parse(edit);
        if (parsed.Errors.Count > 0) return new(false, parsed.Errors.ToArray());
        var rows = await store.Import(current.Id, parsed.Rows, edit.Commit, ct);
        return new(edit.Commit && rows.All(x => x.Outcome is "Imported" or "Imported for review" or "Duplicate"), rows);
    }
}
