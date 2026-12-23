using Dapper;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Time;

namespace Hrms.Infrastructure.Persistence;

public sealed partial class SqlStore : ITimeStore
{
    public Task<Page<CalendarRow>> HolidayCalendars(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<CalendarRow>("org.usp_HolidayCalendar_Page", actor, query, ct);

    public Task<Page<HolidayRow>> HolidayHolidays(int actor, TimeQuery query, CancellationToken ct) =>
        TimePage<HolidayRow>("org.usp_Holiday_Page", actor, query, ct);

    public Task<Saved> HolidayCalendar(int actor, int? id, CalendarEdit edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, edit.LocationId, edit.Name, EffectiveFrom = edit.EffectiveFrom.ToDateTime(default), EffectiveTo = edit.EffectiveTo?.ToDateTime(default), edit.IsActive });
        if (id.HasValue) args.AddDynamicParams(new { HolidayCalendarId = id, edit.RowVer });
        return Change(id.HasValue ? "org.usp_HolidayCalendar_Update" : "org.usp_HolidayCalendar_Create", args, ct);
    }

    public Task<Saved> HolidayHoliday(int actor, int? id, HolidayEdit edit, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, edit.HolidayCalendarId, HolidayDate = edit.HolidayDate.ToDateTime(default), edit.Name, edit.IsActive });
        if (id.HasValue) args.AddDynamicParams(new { HolidayId = id, edit.RowVer });
        return Change(id.HasValue ? "org.usp_Holiday_Update" : "org.usp_Holiday_Create", args, ct);
    }
}
