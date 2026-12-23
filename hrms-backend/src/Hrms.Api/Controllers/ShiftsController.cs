using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Time;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Hrms.Api.Controllers;

[ApiController, Route("api/v1")]
public sealed class ShiftsController(ITimeStore store, CurrentUser current) : ControllerBase
{
    [HttpGet("shifts"), Authorize(Policy = "Org.Read")]
    public Task<Page<ShiftRow>> Shifts([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.ShiftShifts(current.Id, query.Checked(false), ct);

    [HttpGet("shift-assignments"), Authorize(Policy = "Org.Manage")]
    public Task<Page<AssignmentRow>> Assignments([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.ShiftAssignments(current.Id, query.Checked(false), ct);

    [HttpPost("shifts"), Authorize(Policy = "Org.Manage")]
    public async Task<IActionResult> Shift(ShiftEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit, false);
        var result = await store.ShiftShift(current.Id, null, edit, ct);
        return StatusCode(201, result);
    }

    [HttpPatch("shifts/{id:int:min(1)}"), Authorize(Policy = "Org.Manage")]
    public async Task<IActionResult> EditShift(int id, ShiftEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit, true);
        var result = await store.ShiftShift(current.Id, id, edit, ct);
        return Ok(result);
    }

    [HttpPost("shift-assignments"), Authorize(Policy = "Org.Manage")]
    public async Task<IActionResult> Assignment(AssignmentEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit, false);
        var result = await store.ShiftAssignment(current.Id, null, edit, ct);
        return StatusCode(201, result);
    }

    [HttpPatch("shift-assignments/{id:int:min(1)}"), Authorize(Policy = "Org.Manage")]
    public async Task<IActionResult> EditAssignment(int id, AssignmentEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit, true);
        var result = await store.ShiftAssignment(current.Id, id, edit, ct);
        return Ok(result);
    }
}
