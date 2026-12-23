using System.Net;
using Dapper;
using Microsoft.Extensions.DependencyInjection;
using System.Net.Http.Json;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Time;

namespace Hrms.IntegrationTests;

public sealed partial class AuthenticationTests
{
    private const string TimeLeave = Base + "leave/requests";
    private const string Attendance = Base + "attendance/";
    private static readonly DateOnly Friday = new(2025,1,31);
    private string hrLogin = "", ownLogin = "", leadLogin = "";
    private int typeId;
    private async Task SetupTime(bool sandwich = false, decimal negative = 0, bool overnight = false)
    {
        var edit = await SetupWorkforce();
        var lead = await Create("employees",edit);
        var emp = await Create("employees",edit with { EmployeeCode=prefix+"B", WorkEmail=prefix+"b@example.invalid",ManagerId=lead });
        var shift = await Create("shifts",new ShiftEdit(prefix,"Shift",new(overnight ? 22 : 9,0,0),
            new(overnight ? 6 : 18,0,0),overnight,96,true));
        foreach (int id in new[] { lead, emp })
            await Create("shift-assignments",new AssignmentEdit(id,shift,new(2020,1,1),null,true));
        typeId = await Create("leave/types",new TypeEdit(prefix,"Test leave",true,true));
        await Create("leave/policies",new PolicyEdit(edit.LocationId,typeId,new(2024,1,1),null,1,"Monthly",12,true,0,5,true,sandwich,negative,0.5m,20));
        hrLogin = await GrantRole("HRAdmin");
        leadLogin = await GrantRole("Manager",lead);
        ownLogin = await GrantRole("Employee",emp);
        await SignIn(hrLogin);
    }

    private async Task Accrue()
    {
        var result = await client.PostAsJsonAsync(Base+"leave/accruals",new PeriodEdit(new(2025,1,1)));
        result.EnsureSuccessStatusCode();
    }

    private async Task<LeaveRow> Request(string portion, DateOnly last)
    {
        var id = await Create("leave/requests",new LeaveEdit(typeId,Friday,last,portion,"Test"));
        return (await client.GetFromJsonAsync<Page<LeaveRow>>(TimeLeave+"?search="+prefix))!.Items.Single(x => x.Id==id);
    }

    [Theory]
    [InlineData(true,4)]
    [InlineData(false,2)]
    public async Task Sandwich_across_months_and_cancellation(bool sandwich,int days)
    {
        await SetupTime(sandwich,5);
        await SignIn(ownLogin);
        var row = await Request("Full",Friday.AddDays(3));
        Assert.Equal(days,row.Units);
        await SignIn(leadLogin);
        var inbox = await client.GetFromJsonAsync<Page<LeaveRow>>(Base+"leave/approvals");
        Assert.Equal(row.Id,Assert.Single(inbox!.Items).Id);
        (await client.PostAsJsonAsync(TimeLeave+"/"+row.Id+"/approve",new TimeVersion(row.RowVer))).EnsureSuccessStatusCode();
        await SignIn(ownLogin);
        var feb = Base+"leave/ledger?month=2025-02-01";
        Assert.Equal(days-1,(await client.GetFromJsonAsync<Page<LedgerRow>>(feb))!.Total);
        var approved = Assert.Single((await client.GetFromJsonAsync<Page<LeaveRow>>(TimeLeave))!.Items);
        (await client.PostAsJsonAsync(TimeLeave+"/"+row.Id+"/cancel",new TimeVersion(approved.RowVer))).EnsureSuccessStatusCode();
        Assert.Equal(0,(await client.GetFromJsonAsync<Page<LedgerRow>>(feb))!.Items.Sum(i=>i.Amount));
        Assert.Equal(HttpStatusCode.Conflict,(await client.PostAsJsonAsync(TimeLeave+"/"+row.Id+"/cancel",new TimeVersion(approved.RowVer))).StatusCode);
    }

    [Fact]
    public async Task Monthly_posting_once_reserves_two_halves_and_rejects_overlap()
    {
        await SetupTime();
        await Accrue();
        await Accrue();
        await SignIn(ownLogin);
        await Request("AM",Friday);
        await Request("PM",Friday);
        var balance = Assert.Single((await client.GetFromJsonAsync<Page<BalanceRow>>(Base+"leave/balances?month=2025-01-01&search="+prefix))!.Items, r=>r.LeaveTypeId==typeId);
        Assert.Equal(1,balance.Balance);
        Assert.Equal(0,balance.Available);
        Assert.Equal(HttpStatusCode.Conflict,(await client.PostAsJsonAsync(TimeLeave,new LeaveEdit(typeId,Friday,Friday,"AM","Overlap"))).StatusCode);
    }

    [Theory]
    [InlineData(0,409)]
    [InlineData(1,201)]
    public async Task Negative_balance_is_policy_controlled(int limit,int status)
    {
        await SetupTime(negative:limit);
        await SignIn(ownLogin);
        var result = await client.PostAsJsonAsync(TimeLeave,new LeaveEdit(typeId,Friday,Friday,"Full","Test"));
        Assert.Equal(status,(int)result.StatusCode);
    }

    [Fact]
    public async Task Overnight_import_preview_repeat_and_correction()
    {
        await SetupTime(overnight:true);
        var csv = $"EmployeeCode,PunchDateTime,PunchType,DeviceId\n{prefix}B,2025-01-31 22:00,IN,A\n{prefix}B,2025-02-01 06:00,OUT,A";
        async Task<ImportResult> Import(bool commit) => (await (await client.PostAsJsonAsync(Attendance+"imports",
            new ImportEdit(csv,"EmployeeCode","PunchDateTime","PunchType","DeviceId",commit))).Content.ReadFromJsonAsync<ImportResult>())!;
        Assert.False((await Import(false)).Committed);
        Assert.All((await Import(true)).Lines,x=>Assert.Equal("Imported",x.Outcome));
        Assert.All((await Import(true)).Lines,x=>Assert.Equal("Duplicate",x.Outcome));
        await SignIn(ownLogin);
        var url = Attendance+"days?month=2025-01-01";
        Assert.Equal(480,(await client.GetFromJsonAsync<Page<DayRow>>(url))!.Items.First().WorkedMinutes);
        (await client.PostAsJsonAsync(Attendance+"regularisations",new CorrectionEdit(Friday,
            new(2025,1,31,22,0,0),new(2025,2,1,5,0,0),"Test"))).EnsureSuccessStatusCode();
        await SignIn(leadLogin);
        var row = Assert.Single((await client.GetFromJsonAsync<Page<CorrectionRow>>(Attendance+"approvals"))!.Items);
        (await client.PostAsJsonAsync(Attendance+"regularisations/"+row.Id+"/approve",new TimeVersion(row.RowVer))).EnsureSuccessStatusCode();
        await SignIn(ownLogin);
        Assert.Equal(420,(await client.GetFromJsonAsync<Page<DayRow>>(url))!.Items.First().WorkedMinutes);
    }

    [Fact]
    public async Task Payroll_claim_prevents_unlock()
    {
        await SetupTime();
        var month = new PeriodEdit(new(2025,3,1));
        var id = await Create("attendance/locks",month);
        var payroll = await GrantRole("PayrollAdmin");
        var actor = (await scope.ServiceProvider.GetRequiredService<ISessions>().Credentials(payroll,null,default))!.UserId;
        var claimed = await db.QuerySingleAsync<int>("att.usp_Period_Claim",
            new { ActorUserId=actor, Month=month.Month.ToDateTime(default) },transaction,
            commandType:System.Data.CommandType.StoredProcedure);
        Assert.Equal(id,claimed);
        await SignIn(hrLogin);
        var row = (await client.GetFromJsonAsync<Page<LockRow>>(Attendance+"locks?search=2025-03"))!.Items.Single(x=>x.Id==id);
        Assert.True(row.PayrollUsed);
        var result = await client.PostAsJsonAsync(Attendance+"locks/"+id+"/unlock",new UnlockEdit(row.RowVer,"Test"));
        Assert.Equal(HttpStatusCode.Conflict,result.StatusCode);
        Assert.Contains("Payroll-claimed",await result.Content.ReadAsStringAsync());
    }

    [Fact]
    public async Task Manager_cannot_approve_own_leave()
    {
        await SetupTime(negative:1);
        await SignIn(leadLogin);
        var row = await Request("Full",Friday);
        var inbox = await client.GetFromJsonAsync<Page<LeaveRow>>(Base+"leave/approvals");
        Assert.Empty(inbox!.Items);
        var result = await client.PostAsJsonAsync(TimeLeave+"/"+row.Id+"/approve",new TimeVersion(row.RowVer));
        Assert.Equal(HttpStatusCode.Forbidden,result.StatusCode);
    }

    [Fact]
    public async Task Closed_month_preserves_snapshot_and_rejects_leave_at_month_edge()
    {
        await SetupTime(negative:5);
        var id = await Create("attendance/locks",new PeriodEdit(new(2025,2,1)));
        var locked = await client.GetFromJsonAsync<Page<LockRow>>(Attendance+"locks?search=2025-02");
        Assert.True(locked!.Items.Single(x=>x.Id==id).IsLocked);
        await SignIn(ownLogin);
        var days = await client.GetFromJsonAsync<Page<DayRow>>(Attendance+"days?month=2025-02-01");
        Assert.Equal(28,days!.Total);
        Assert.All(days.Items,x=>Assert.True(x.IsLocked));
        Assert.Equal(HttpStatusCode.Conflict,(await client.PostAsJsonAsync(TimeLeave,
            new LeaveEdit(typeId,Friday,Friday.AddDays(3),"Full","Cross month"))).StatusCode);
    }

    [Fact]
    public async Task Unlock_requires_version_and_reason_and_allows_reclose()
    {
        await SetupTime();
        var month = new PeriodEdit(new(2024,2,1));
        var id = await Create("attendance/locks",month);
        var row = (await client.GetFromJsonAsync<Page<LockRow>>(Attendance+"locks?search=2024-02"))!.Items.Single(x=>x.Id==id);
        var url = Attendance+"locks/"+id+"/unlock";
        Assert.Equal(HttpStatusCode.BadRequest,(await client.PostAsJsonAsync(url,new UnlockEdit(row.RowVer," "))).StatusCode);
        (await client.PostAsJsonAsync(url,new UnlockEdit(row.RowVer,"Correct missing punches"))).EnsureSuccessStatusCode();
        Assert.NotEqual(id,await Create("attendance/locks",month));
    }

    [Fact]
    public async Task Calendar_uses_location_and_own_scope_and_excludes_holiday()
    {
        await SetupTime(negative:5);
        var policy = (await client.GetFromJsonAsync<Page<PolicyRow>>(Base+"leave/policies?pageSize=100"))!.Items.Single(p=>p.LeaveTypeId==typeId);
        var calendar = await Create("holiday-calendars",new CalendarEdit(policy.LocationId,prefix,new(2025,1,1),null,true));
        await Create("holidays",new HolidayEdit(calendar,Friday,prefix,true));
        Assert.Contains((await client.GetFromJsonAsync<Page<HolidayRow>>(Base+"holidays?search="+prefix))!.Items,h=>h.HolidayCalendarId==calendar);
        await SignIn(ownLogin);
        var team = (await client.GetFromJsonAsync<Page<TeamRow>>(Base+"leave/calendar?month=2025-01-01&pageSize=100"))!;
        Assert.Equal(31,team.Total);
        var summary = (await client.GetFromJsonAsync<Page<CalendarCount>>(Base+"leave/calendar/summary?month=2025-01-01&pageSize=31"))!;
        Assert.Equal(31,summary.Total);
        Assert.All(summary.Items, item=>Assert.Equal(1,item.People));
        Assert.Equal(1,summary.Items.Last().Holidays);
        var selected = await client.GetFromJsonAsync<Page<TeamRow>>(Base+"leave/calendar?month=2025-01-01&day=2025-01-31");
        Assert.Single(selected!.Items);
        Assert.True(team.Items.Last().IsHoliday);
        Assert.All(team.Items,r=>Assert.Equal(prefix+"B",r.EmployeeCode));
        Assert.Equal(HttpStatusCode.Conflict,(await client.PostAsJsonAsync(TimeLeave,
            new LeaveEdit(typeId,Friday,Friday,"Full","Holiday"))).StatusCode);
    }

    [Fact]
    public async Task Read_models_are_compatible_with_all_time_procedures()
    {
        await SetupTime();
        foreach (var path in new[] { "shifts","shift-assignments","holiday-calendars","holidays","leave/types",
            "leave/policies","leave/ledger","leave/balances","attendance/punches","attendance/days",
            "attendance/regularisations","attendance/approvals","leave/requests","leave/approvals","leave/calendar" })
        {
            var month = DateTime.UtcNow.AddMinutes(330).ToString("yyyy-MM");
            var res = await client.GetAsync(Base+path+"?month="+month+"-01&pageSize=5");
            Assert.True(res.IsSuccessStatusCode,path+" returned "+res.StatusCode);
        }
    }

    [Fact]
    public async Task Punch_self_and_forbid_import()
    {
        Assert.Equal(HttpStatusCode.Unauthorized,(await client.GetAsync(Attendance+"days?month=2025-01-01")).StatusCode);
        await SetupTime();
        await SignIn(ownLogin);
        (await client.PostAsync(Attendance+"check-in",null)).EnsureSuccessStatusCode();
        (await client.PostAsync(Attendance+"check-out",null)).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Forbidden,(await client.PostAsJsonAsync(Attendance+"imports",new {})).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,(await client.GetAsync(Base+"leave/approvals")).StatusCode);
        Assert.Equal(HttpStatusCode.Conflict,(await client.PostAsync(Attendance+"check-out",null)).StatusCode);
    }
}
