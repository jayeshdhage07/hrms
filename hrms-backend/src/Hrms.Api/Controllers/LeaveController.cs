using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Time;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Hrms.Api.Controllers;

[ApiController, Route("api/v1")]
public sealed class LeaveController(ITimeStore store, CurrentUser current) : ControllerBase
{
    [HttpGet("leave/types"), Authorize(Policy = "Leave.Read")]
    public Task<Page<TypeRow>> Types([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.LeaveTypes(current.Id, query.Checked(false), ct);

    [HttpGet("leave/policies"), Authorize(Policy = "Leave.Manage")]
    public Task<Page<PolicyRow>> Policies([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.LeavePolicies(current.Id, query.Checked(false), ct);

    [HttpGet("leave/ledger"), Authorize(Policy = "Leave.Read")]
    public Task<Page<LedgerRow>> Ledger([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.LeaveLedger(current.Id, query.Checked(true), ct);

    [HttpGet("leave/balances"), Authorize(Policy = "Leave.Read")]
    public Task<Page<BalanceRow>> Balances([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.LeaveBalances(current.Id, query.Checked(true), ct);

    [HttpGet("leave/requests"), Authorize(Policy = "Leave.Read")]
    public Task<Page<LeaveRow>> Requests([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.LeaveRequests(current.Id, query.Checked(false), ct);

    [HttpGet("leave/approvals"), Authorize(Policy = "Leave.Approve")]
    public Task<Page<LeaveRow>> Inbox([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.LeaveInbox(current.Id, query.Checked(false), ct);

    [HttpGet("leave/calendar"), Authorize(Policy = "Leave.Calendar")]
    public Task<Page<TeamRow>> Calendar([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.LeaveCalendar(current.Id, query.Checked(true), ct);

    [HttpGet("leave/calendar/summary"), Authorize(Policy = "Leave.Calendar")]
    public Task<Page<CalendarCount>> Summary([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.CalendarSummary(current.Id, query.Checked(true), ct);

    [HttpPost("leave/types"), Authorize(Policy = "Leave.Manage")]
    public async Task<IActionResult> Type(TypeEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit, false);
        var result = await store.LeaveType(current.Id, null, edit, ct);
        return StatusCode(201, result);
    }

    [HttpPatch("leave/types/{id:int:min(1)}"), Authorize(Policy = "Leave.Manage")]
    public async Task<IActionResult> EditType(int id, TypeEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit, true);
        var result = await store.LeaveType(current.Id, id, edit, ct);
        return Ok(result);
    }

    [HttpPost("leave/policies"), Authorize(Policy = "Leave.Manage")]
    public async Task<IActionResult> Policy(PolicyEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit);
        var result = await store.LeavePolicy(current.Id, edit, ct);
        return StatusCode(201, result);
    }

    [HttpPost("leave/policies/{id:int:min(1)}/close"), Authorize(Policy = "Leave.Manage")]
    public async Task<IActionResult> Close(int id, CloseEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit);
        await store.LeaveClose(current.Id, id, edit, ct);
        return NoContent();
    }

    [HttpPost("leave/accruals"), Authorize(Policy = "Leave.Manage")]
    public async Task<IActionResult> Accrue(PeriodEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit);
        var result = await store.LeaveAccrue(current.Id, edit, ct);
        return Ok(new { Posted = result });
    }

    [HttpPost("leave/adjustments"), Authorize(Policy = "Leave.Manage")]
    public async Task<IActionResult> Adjust(AdjustmentEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit);
        await store.LeaveAdjust(current.Id, edit, ct);
        return NoContent();
    }

    [HttpPost("leave/requests"), Authorize(Policy = "Leave.Apply")]
    public async Task<IActionResult> Apply(LeaveEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit);
        var result = await store.LeaveApply(current.Id, edit, ct);
        return StatusCode(201, result);
    }

    [HttpPost("leave/requests/{id:int:min(1)}/approve"), Authorize(Policy = "Leave.Approve")]
    public async Task<IActionResult> Approve(int id, TimeVersion edit, CancellationToken ct)
    {
        TimeRules.Check(edit);
        await store.LeaveApprove(current.Id, id, edit, ct);
        return NoContent();
    }

    [HttpPost("leave/requests/{id:int:min(1)}/reject"), Authorize(Policy = "Leave.Approve")]
    public async Task<IActionResult> Reject(int id, TimeVersion edit, CancellationToken ct)
    {
        TimeRules.Check(edit);
        await store.LeaveReject(current.Id, id, edit, ct);
        return NoContent();
    }

    [HttpPost("leave/requests/{id:int:min(1)}/cancel"), Authorize(Policy = "Leave.Apply")]
    public async Task<IActionResult> Cancel(int id, TimeVersion edit, CancellationToken ct)
    {
        TimeRules.Check(edit);
        await store.LeaveCancel(current.Id, id, edit, ct);
        return NoContent();
    }
}
