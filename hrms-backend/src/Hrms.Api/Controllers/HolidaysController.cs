using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Time;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Hrms.Api.Controllers;

[ApiController, Route("api/v1")]
public sealed class HolidaysController(ITimeStore store, CurrentUser current) : ControllerBase
{
    [HttpGet("holiday-calendars"), Authorize(Policy = "Holiday.Read")]
    public Task<Page<CalendarRow>> Calendars([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.HolidayCalendars(current.Id, query.Checked(false), ct);

    [HttpGet("holidays"), Authorize(Policy = "Holiday.Read")]
    public Task<Page<HolidayRow>> Holidays([FromQuery] TimeQuery query, CancellationToken ct) =>
        store.HolidayHolidays(current.Id, query.Checked(false), ct);

    [HttpPost("holiday-calendars"), Authorize(Policy = "Holiday.Manage")]
    public async Task<IActionResult> Calendar(CalendarEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit, false);
        var result = await store.HolidayCalendar(current.Id, null, edit, ct);
        return StatusCode(201, result);
    }

    [HttpPatch("holiday-calendars/{id:int:min(1)}"), Authorize(Policy = "Holiday.Manage")]
    public async Task<IActionResult> EditCalendar(int id, CalendarEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit, true);
        var result = await store.HolidayCalendar(current.Id, id, edit, ct);
        return Ok(result);
    }

    [HttpPost("holidays"), Authorize(Policy = "Holiday.Manage")]
    public async Task<IActionResult> Holiday(HolidayEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit, false);
        var result = await store.HolidayHoliday(current.Id, null, edit, ct);
        return StatusCode(201, result);
    }

    [HttpPatch("holidays/{id:int:min(1)}"), Authorize(Policy = "Holiday.Manage")]
    public async Task<IActionResult> EditHoliday(int id, HolidayEdit edit, CancellationToken ct)
    {
        TimeRules.Check(edit, true);
        var result = await store.HolidayHoliday(current.Id, id, edit, ct);
        return Ok(result);
    }
}
