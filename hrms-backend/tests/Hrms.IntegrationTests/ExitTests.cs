using System.Net;
using System.Net.Http.Json;
using Microsoft.Extensions.DependencyInjection;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Audit;
using Hrms.Application.Features.Exits;
using Hrms.Application.Features.Reports;
using Hrms.Application.Features.Settlements;
using Hrms.Application.Features.Time;

namespace Hrms.IntegrationTests;

public sealed partial class AuthenticationTests
{
    private async Task<Saved> ChangeExit(string path,object edit)
    {
        var response = await client.PostAsJsonAsync(Base+path,edit);
        Assert.True(response.IsSuccessStatusCode,$"{path} failed with {response.StatusCode} {await response.Content.ReadAsStringAsync()}");
        return (await response.Content.ReadFromJsonAsync<Saved>())!;
    }

    private async Task<(Saved Exit,Saved Draft)> PrepareExit(bool clear=true)
    {
        var draft = await StartRun(false);
        hrLogin = await GrantRole("HRAdmin");
        await SignIn(hrLogin);
        var emp = (await client.GetFromJsonAsync<Hrms.Application.Features.Employees.Employee>(Employees+"/"+employee))!;
        var type = await Create("leave/types",new TypeEdit(prefix,"Earned",true,true));
        await Create("leave/policies",new PolicyEdit(emp.LocationId,type,new(2024,1,1),null,1,"Monthly",12,true,0,5,true,false,0,.5m,20));
        (await client.PostAsJsonAsync(Base+"leave/adjustments",
            new AdjustmentEdit(employee,type,June,2,"Approved credit"))).EnsureSuccessStatusCode();
        await Create("exits/policies",new ExitPolicyEdit("Permanent",new(2026,4,1),30,type,30));
        var x = await ChangeExit($"employees/{employee}/exits",new Resignation(new(2026,6,30),new(2026,5,31)));
        var path = $"exits/{x.Id}";
        var row = await client.GetFromJsonAsync<SeparationRow>(Base+path);
        Assert.Equal(new DateTime(2026,6,30),row!.NoticeEnd);
        var owners = await client.GetFromJsonAsync<Page<OwnerRow>>(Base+path+"/owners");
        var hrId=(await scope.ServiceProvider.GetRequiredService<ISessions>().Credentials(hrLogin,null,default))!.UserId;
        var owner = Assert.Single(owners!.Items,o=>o.Id==hrId);
        x = await ChangeExit(path+"/accept",new ExitDecision(x.RowVer,new(2026,6,30),Owners:[new("IT",owner.Id)]));
        var item = Assert.Single((await client.GetFromJsonAsync<Page<ChecklistRow>>(Base+path+"/clearances"))!.Items);
        if(clear) x = await ChangeExit(path+$"/clearances/{item.Id}/complete",new ExitDecision(x.RowVer,Note:"Returned"));
        await Create("attendance/locks",new PeriodEdit(June));
        return (x,draft);
    }

    private static SettlementEdit Final(Saved x) => new(x.RowVer,7652,30000,26000,500,0,0,0,"APP-01",true);

    [Fact] public async Task Exit_through_publication_ledger_and_closure()
    {
        var (x,draft)=await PrepareExit();
        await SignIn(maker);
        var r=await MoveRun(draft,"calculate");
        await SignIn(checker);
        await MoveRun(await MoveRun(r,"approve"),"lock");
        await SignIn(maker);
        var s=await ChangeExit($"exits/{x.Id}/settlements",Final(x));
        string path="settlements/"+s.Id;
        var calc=(await client.GetFromJsonAsync<SettlementView>(Base+path))!;
        Assert.True(calc.IsMaker);
        Assert.Equal(91500,calc.Result.Net);
        Assert.Equal(0,calc.Result.SalaryOutstanding);
        var csv=await client.GetStringAsync(Base+"reports/payroll/csv?fromDate=2026-06-01&toDate=2026-06-30&search="+prefix);
        Assert.Contains("7652.00",csv);
        Assert.DoesNotContain("91500.00",csv);
        await SignIn(checker);
        s=await ChangeExit(path+"/approve",new SettlementVersion(s.RowVer));
        s=await ChangeExit(path+"/publish",new SettlementVersion(s.RowVer));
        var pdf=await client.GetStringAsync(Base+path+"/statement");
        Assert.StartsWith("%PDF",pdf);
        Assert.Contains("91500.00",pdf);
        await SignIn(hrLogin);
        await ChangeExit($"exits/{x.Id}/close",new ExitDecision(x.RowVer,Note:"Receipt #1"));
        Assert.Equal("Closed",(await client.GetFromJsonAsync<SeparationRow>(Base+"exits/"+x.Id))!.Stage);
        var ledger=await client.GetFromJsonAsync<Page<LedgerRow>>(Base+"leave/ledger?month=2026-06-01&search="+prefix);
        Assert.Equal(0,ledger!.Items.Sum(i=>i.Amount));
        Assert.Contains(ledger.Items,i=>i.Amount==-2);
        Assert.Equal(HttpStatusCode.Unauthorized,(await Post("login",new {email=ownLogin,password})).StatusCode);
    }

    [Fact] public async Task Exit_blocks_incomplete_clearance()
    {
        var (x,_)=await PrepareExit(false);
        await SignIn(maker);
        var response=await client.PostAsJsonAsync(Base+$"exits/{x.Id}/settlements",Final(x));
        Assert.Equal(HttpStatusCode.Conflict,response.StatusCode);
        Assert.Contains("clearance",await response.Content.ReadAsStringAsync());
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task Exit_rejects_self_approval_and_duplicate_lock(bool lockFirst)
    {
        var (x,draft)=await PrepareExit();
        await SignIn(maker);
        var run=await MoveRun(draft,"calculate");
        await SignIn(checker);
        await MoveRun(await MoveRun(run,"approve"),"lock");
        await SignIn(maker);
        var s=await ChangeExit($"exits/{x.Id}/settlements",Final(x));
        var path=$"settlements/{s.Id}/approve";
        if(lockFirst)
        {
            await SignIn(checker);
            s=await ChangeExit(path,new SettlementVersion(s.RowVer));
        }
        var response=await client.PostAsJsonAsync(Base+path,new SettlementVersion(s.RowVer));
        Assert.Equal(lockFirst ? HttpStatusCode.Conflict : HttpStatusCode.Forbidden,response.StatusCode);
    }

    [Fact] public async Task Scoped_reports_dashboard_and_audit()
    {
        const string query="?fromDate=2025-01-01&toDate=2025-01-03";
        Assert.Equal(HttpStatusCode.Unauthorized,(await client.GetAsync(Base+"dashboard")).StatusCode);
        await SetupTime();
        await SignIn(leadLogin);
        var reports=Base+"reports/";
        Assert.Equal(HttpStatusCode.Forbidden,(await client.GetAsync(reports+"headcount/csv"+query)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,(await client.GetAsync(reports+"payroll"+query)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,(await client.GetAsync(Base+"audit/events")).StatusCode);
        var staff=(await client.GetFromJsonAsync<Page<ReportRow>>(reports+"headcount"+query))!;
        Assert.Equal(1,staff.Items.Sum(i=>i.Closing));
        var days=(await client.GetFromJsonAsync<Page<ReportRow>>(reports+"attendance"+query))!;
        Assert.Equal(3,days.Total);
        Assert.All(days.Items,i=>Assert.Equal(prefix+"B",i.Label));
        var cards=await client.GetFromJsonAsync<Card[]>(Base+"dashboard");
        Assert.DoesNotContain(cards!,c=>c.Unit=="INR");
        await SignIn(hrLogin);
        foreach(var kind in new[]{"headcount","attrition","attendance"})
            Assert.True((await client.GetByteArrayAsync(reports+kind+"/csv"+query)).Length>20);
        await SignIn();
        var events=(await client.GetFromJsonAsync<Page<AuditEvent>>(Base+"audit/events?search=Report.attendance&pageSize=1"))!;
        Assert.True(events.Total>=2);
        var current=Assert.Single(events.Items);
        Assert.Equal("Export",current.Action);
        Assert.Equal(current,await client.GetFromJsonAsync<AuditEvent>(Base+"audit/events/"+current.Id));
    }

    [Fact] public async Task Self_resignation_can_be_withdrawn_and_unrelated_employee_denied()
    {
        await SetupTime();
        await SignIn(leadLogin);
        var exit=await ChangeExit("exits",new Resignation(DateOnly.FromDateTime(DateTime.UtcNow).AddDays(45)));
        await SignIn(ownLogin);
        Assert.Equal(HttpStatusCode.NotFound,(await client.GetAsync(Base+"exits/"+exit.Id)).StatusCode);
        await SignIn(leadLogin);
        await ChangeExit($"exits/{exit.Id}/withdraw",new ExitDecision(exit.RowVer));
        Assert.Equal("Withdrawn",(await client.GetFromJsonAsync<SeparationRow>(Base+"exits/"+exit.Id))!.Stage);
    }
}
