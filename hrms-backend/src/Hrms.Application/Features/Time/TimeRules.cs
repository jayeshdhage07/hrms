using FluentValidation;
using Hrms.Domain;

namespace Hrms.Application.Features.Time;

public static class TimeRules
{
    private static readonly TimeZoneInfo Zone = TimeZoneInfo.FindSystemTimeZoneById("India Standard Time");

    public static DateTime Utc(DateTime local)
    {
        if (local.Kind != DateTimeKind.Unspecified || local.Year is < 1900 or > 9900) throw new RequestFailure(400);
        return TimeZoneInfo.ConvertTimeToUtc(local, Zone);
    }

    private static bool Text(string? v, int max = 300) => !string.IsNullOrWhiteSpace(v) && v.Length <= max;
    private static bool Dates(DateOnly first, DateOnly? last) =>
        first.Year is >= 1900 and <= 9900 && (last == null || last >= first && last.Value.Year <= 9900);
    private static bool Days(decimal n) => n is > -10000000 and < 10000000 && decimal.Round(n, 2) == n;

    public static void Check(object input, bool updating = false)
    {
        bool Version(byte[]? bytes) => updating ? bytes is { Length: 8 } : bytes is null;
        bool valid = input switch
        {
            ShiftEdit s => Version(s.RowVer) && Text(s.Code,20) && Text(s.Name,100) && s.WeeklyOffMask is <= 127 &&
                s.StartTime >= TimeSpan.Zero && s.EndTime >= TimeSpan.Zero && s.StartTime.TotalDays < 1 &&
                s.EndTime.TotalDays < 1 && (s.EndsNextDay ? s.EndTime < s.StartTime : s.EndTime > s.StartTime),
            AssignmentEdit a => Version(a.RowVer) && a.EmployeeId > 0 && a.ShiftId > 0 && Dates(a.EffectiveFrom,a.EffectiveTo),
            CalendarEdit c => Version(c.RowVer) && c.LocationId > 0 && Text(c.Name,100) && Dates(c.EffectiveFrom,c.EffectiveTo),
            HolidayEdit h => Version(h.RowVer) && h.HolidayCalendarId > 0 && Text(h.Name,100) && Dates(h.HolidayDate,null),
            CorrectionEdit c => c.InLocal < c.OutLocal && c.InLocal.Kind == DateTimeKind.Unspecified &&
                c.OutLocal.Kind == DateTimeKind.Unspecified && DateOnly.FromDateTime(c.InLocal) == c.WorkDate &&
                c.OutLocal - c.InLocal <= TimeSpan.FromDays(1) && Text(c.Reason),
            PeriodEdit p => p.Month.Day == 1 && Dates(p.Month,null),
            UnlockEdit u => u.RowVer is { Length: 8 } && Text(u.Reason),
            TimeVersion v => v.RowVer is { Length: 8 },
            TypeEdit t => Version(t.RowVer) && Text(t.Code,20) && Text(t.Name,100),
            PolicyEdit p => p.LeaveTypeId > 0 && p.LocationId > 0 && Dates(p.EffectiveFrom,p.EffectiveTo) &&
                p.YearStartMonth is >= 1 and <= 12 && DomainEnum.IsDefined<LeaveFrequency>(p.Frequency) &&
                p.EligibilityDays is >= 0 and <= 36500 && p.MinDays > 0 && p.MaxDays >= p.MinDays &&
                new[] { p.AnnualDays, p.MinDays, p.MaxDays, p.NegativeLimit, p.CarryLimit }.All(x => x >= 0 && Days(x)),
            CloseEdit c => c.RowVer is { Length: 8 } && Dates(c.EffectiveTo,null),
            AdjustmentEdit a => a.EmployeeId > 0 && a.LeaveTypeId > 0 && Dates(a.EntryDate,null) &&
                a.Amount != 0 && Days(a.Amount) && Text(a.Reason),
            LeaveEdit l => new LeaveValidator().Validate(l).IsValid,
            _ => false
        };
        if (!valid) throw new RequestFailure(400);
    }

    private sealed class LeaveValidator : AbstractValidator<LeaveEdit>
    {
        public LeaveValidator()
        {
            RuleFor(x => x.LeaveTypeId).GreaterThan(0);
            RuleFor(x => x.Reason).NotEmpty().MaximumLength(300);
            RuleFor(x => x).Must(x => Dates(x.FromDate,x.ToDate) && (x.Portion == nameof(LeavePortion.Full) ||
                x.FromDate == x.ToDate && x.Portion is nameof(LeavePortion.AM) or nameof(LeavePortion.PM)));
        }
    }
}
