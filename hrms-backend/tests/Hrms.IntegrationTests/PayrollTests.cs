using System.Net;
using System.Net.Http.Json;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Bank;
using Hrms.Application.Features.Payroll;
using Hrms.Application.Features.Statutory;
using Hrms.Application.Features.Time;

namespace Hrms.IntegrationTests;

public sealed partial class AuthenticationTests
{
    private const string Pay = Base+"payroll/";
    private static readonly DateOnly June = new(2026,6,1);
    private string maker = "", checker = "";
    private int employee, unrelated;
    private async Task<Saved> SendPay(string path,object body)
    {
        var response = await client.PostAsJsonAsync(Pay+path,body);
        Assert.True(response.IsSuccessStatusCode,$"{path} {response.StatusCode} {await response.Content.ReadAsStringAsync()}");
        return (await response.Content.ReadFromJsonAsync<Saved>())!;
    }

    private async Task<Saved> StartRun(bool close = true)
    {
        var edit = await SetupWorkforce();
        employee = await Create("employees",edit with { Gender="M" });
        unrelated = await Create("employees",edit with {EmployeeCode=prefix+"B",WorkEmail=prefix+"b@example.invalid"});
        var shift = await Create("shifts",new ShiftEdit(prefix,"Shift",new(9,0,0),new(18,0,0),false,96,true));
        await Create("shift-assignments",new AssignmentEdit(employee,shift,new(2020,1,1),null,true));
        await Create("shift-assignments",new AssignmentEdit(unrelated,shift,new(2020,1,1),null,true));
        var path = Employees+"/"+employee;
        (await client.PutAsJsonAsync(path+"/bank",new BankEdit(null,"000011112222","Test Bank","TEST0000123",
            new(2020,1,1),null,null))).EnsureSuccessStatusCode();
        (await client.PutAsJsonAsync(path+"/statutory",new StatutoryEdit(null,"ABCDE1234F","1234","123456780000",
            "1111222233",new(2020,1,1),null,null))).EnsureSuccessStatusCode();
        if (close) await Create("attendance/locks",new PeriodEdit(June));
        maker = await GrantRole("PayrollAdmin");
        checker = await GrantRole("PayrollAdmin");
        ownLogin = await GrantRole("Employee",employee);
        await SignIn(ownLogin);
        var tax = await SendPay("declarations",new TaxEdit(2026,"New"));
        Assert.Equal(HttpStatusCode.Forbidden,(await client.GetAsync(Pay+"runs")).StatusCode);
        await SignIn(maker);
        (await client.PostAsJsonAsync(Pay+$"declarations/{tax.Id}/review",new TaxReview(tax.RowVer,true,"Resident, verified"))).EnsureSuccessStatusCode();
        var part = await SendPay("components",new ComponentEdit("C"+prefix,"Basic","Wage",true,true,true));
        var structure = await SendPay("structures",new StructureEdit(prefix,[new(part.Id,9000)]));
        await SendPay("salaries",new SalaryEdit(employee,structure.Id,June,null,"Capped",true,0,"Assess",false,false,false,true,false));
        var run = await SendPay("runs",new DraftEdit(June,June.AddDays(29),[employee]));
        return await SendPay($"runs/{run.Id}/adjust",new PayAdjustmentEdit(run.RowVer,employee,0,"Paid training"));
    }

    private Task<Saved> MoveRun(Saved r,string action) => SendPay($"runs/{r.Id}/{action}",new Transition(r.RowVer));
    private async Task<HttpStatusCode> Refuse(Saved r,string action) =>
        (await client.PostAsJsonAsync(Pay+$"runs/{r.Id}/{action}",new Transition(r.RowVer))).StatusCode;

    [Fact]
    public async Task Payroll_locked_outputs_and_own_scope()
    {
        Assert.Equal(HttpStatusCode.Unauthorized,(await client.GetAsync(Pay+"runs")).StatusCode);
        var draft = await StartRun();
        var run = await MoveRun(await MoveRun(draft,"calculate"),"calculate");
        var path = Pay+$"runs/{run.Id}/";
        var member = Assert.Single((await client.GetFromJsonAsync<Page<MemberRow>>(path+"members"))!.Items);
        Assert.Equal(7652,member.Net);
        var current = (await client.GetFromJsonAsync<Page<RunRow>>(Pay+"runs"))!.Items.Single(x=>x.Id==run.Id);
        Assert.Equal(2,current.Revision);
        Assert.True(current.IsMaker);
        await SignIn(checker);
        var locked = await MoveRun(await MoveRun(run,"approve"),"lock");
        foreach (var name in new[]{"bank","registers/PF","registers/ESI","registers/PT","registers/LWF","registers/Form138","registers/Form130"})
        {
            var csv = await client.GetStringAsync(path+name);
            Assert.Contains(prefix,csv);
            Assert.DoesNotContain("000011112222",csv);
            Assert.DoesNotContain("ABCDE1234F",csv);
            if (name=="bank") Assert.Contains("7652.00",csv);
        }
        await MoveRun(locked,"publish");
        await SignIn(ownLogin);
        var slip = Assert.Single((await client.GetFromJsonAsync<Page<PayslipRow>>(Pay+"payslips"))!.Items);
        string pdf = Pay+"payslips/"+slip.Id;
        var content = await client.GetStringAsync(pdf);
        Assert.StartsWith("%PDF-",content);
        Assert.Contains("7652.00",content);
        Assert.DoesNotContain("000011112222",content);
        Assert.Equal(HttpStatusCode.Forbidden,(await client.GetAsync(path+"bank")).StatusCode);
        await SignIn(await GrantRole("Employee",unrelated));
        Assert.Empty((await client.GetFromJsonAsync<Page<PayslipRow>>(Pay+"payslips"))!.Items);
        Assert.Equal(HttpStatusCode.NotFound,(await client.GetAsync(pdf)).StatusCode);
    }

    [Fact]
    public async Task Payroll_history_blocks_retirement_and_rejects_free_text_audit_reasons()
    {
        var calculated = await MoveRun(await StartRun(), "calculate");
        await SignIn(checker);
        var transition = new Transition(calculated.RowVer, "Unstructured text");
        Assert.Equal(HttpStatusCode.BadRequest,
            (await client.PostAsJsonAsync(Pay+$"runs/{calculated.Id}/withdraw",transition)).StatusCode);
        await SendPay($"runs/{calculated.Id}/withdraw",transition with { Reason="Tax" });
        await SignIn();
        var path = Employees+"/"+employee;
        var row = await client.GetFromJsonAsync<Hrms.Application.Features.Employees.Employee>(path);
        var result = await DeleteVersion(client,path,row!.RowVer);
        Assert.Equal(HttpStatusCode.Conflict,result.StatusCode);
        Assert.Contains("payroll history",await result.Content.ReadAsStringAsync());
    }

    [Fact] public async Task Payroll_requires_independent_checker()
    {
        var r = await MoveRun(await StartRun(),"calculate");
        Assert.Equal(HttpStatusCode.Forbidden,await Refuse(r,"approve"));
    }

    [Fact] public async Task Payroll_blocks_unclaimed_period()
        => Assert.Equal(HttpStatusCode.Conflict,await Refuse(await StartRun(false),"calculate"));

    [Fact] public async Task Payroll_blocks_duplicate_employee()
    {
        await StartRun(false);
        Assert.Equal(HttpStatusCode.Conflict,(await client.PostAsJsonAsync(Pay+"runs",
            new DraftEdit(June,June.AddDays(29),[employee]))).StatusCode);
    }

    [Fact] public async Task Payroll_blocks_stale_declaration()
    {
        var r = await MoveRun(await StartRun(),"calculate");
        await SignIn(ownLogin);
        await SendPay("declarations",new TaxEdit(2026,"Old"));
        await SignIn(checker);
        Assert.Equal(HttpStatusCode.Conflict,await Refuse(r,"approve"));
    }

    [Fact] public async Task Payroll_locked_run_prevents_employee_retirement()
    {
        var run = await MoveRun(await StartRun(),"calculate");
        await SignIn(checker);
        var locked = await MoveRun(await MoveRun(run,"approve"),"lock");
        Assert.Single((await client.GetFromJsonAsync<Page<MemberRow>>(Pay+$"runs/{locked.Id}/members"))!.Items);
        await SignIn();
        var path = Employees+"/"+employee;
        var row = await client.GetFromJsonAsync<Hrms.Application.Features.Employees.Employee>(path);
        var result = await DeleteVersion(client,path,row!.RowVer);
        Assert.Equal(HttpStatusCode.Conflict,result.StatusCode);
        Assert.Contains("payroll history",await result.Content.ReadAsStringAsync());
    }

    [Fact] public async Task Payroll_locked_run_cannot_change()
    {
        var r = await MoveRun(await StartRun(),"calculate");
        await SignIn(checker);
        var locked = await MoveRun(await MoveRun(r,"approve"),"lock");
        Assert.Equal(HttpStatusCode.Conflict,await Refuse(locked,"calculate"));
    }

    [Fact] public async Task Payroll_arrears_reference_locked_source_once()
    {
        var r = await MoveRun(await StartRun(),"calculate");
        await SignIn(checker);
        await MoveRun(await MoveRun(r,"approve"),"lock");
        var original = Assert.Single((await client.GetFromJsonAsync<Page<MemberRow>>(Pay+$"runs/{r.Id}/members"))!.Items);
        await SignIn(await GrantRole("HRAdmin"));
        await Create("attendance/locks",new PeriodEdit(June.AddMonths(1)));
        await SignIn(maker);
        var next = await SendPay("runs",new DraftEdit(June.AddMonths(1),new(2026,7,31),[employee]));
        var path = $"runs/{next.Id}/adjust";
        next = await SendPay(path,new PayAdjustmentEdit(next.RowVer,employee,0,"Paid training"));
        var arrear = new PayAdjustmentEdit(next.RowVer,employee,SourceResultId:original.ResultId,
            Amount:1000,Reference:prefix,RecoveryApproved:true);
        next = await MoveRun(await SendPay(path,arrear),"calculate");
        var revised = Assert.Single((await client.GetFromJsonAsync<Page<MemberRow>>(Pay+$"runs/{next.Id}/members"))!.Items);
        Assert.Equal(10000,revised.Gross);
        Assert.Equal(8550,revised.Net);
        Assert.Equal(HttpStatusCode.Conflict,(await client.PostAsJsonAsync(Pay+path,arrear with {RowVer=next.RowVer})).StatusCode);
    }
}
