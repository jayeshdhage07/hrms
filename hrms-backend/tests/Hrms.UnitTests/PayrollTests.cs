using Hrms.Application.Features.Payroll;

namespace Hrms.UnitTests;

public sealed class PayrollTests
{
    private static readonly Rules Policy = new(50,50,8.33m,.5m,.5m,500,25000,2500,[6,12],4,150000,5000000,60,
        new(75000,1200000,60000,true,[[0,0],[400000,5],[800000,10],[1200000,15],[1600000,20],[2000000,25],[2400000,30]]),
        new(50000,500000,12500,false,[[0,0],[250000,5],[500000,20],[1000000,30]]),[4,10]);
    private static readonly DateOnly Start = new(2026,4,1);
    private static readonly Rate[] Rates = [
        new(1,"PF",Start,new(2026,9,16), EmployeePercent:12,EmployerPercent:12,WageCeiling:15000),
        new(2,"PF",new(2026,9,17), EmployeePercent:12,EmployerPercent:12,WageCeiling:25000),
        new(3,"ESI",Start,EmployeePercent:.75m,EmployerPercent:3.25m,WageCeiling:21000),
        new(4,"PT",Start,null,"MH","M",0,7500,null,0),
        new(5,"PT",Start,null,"MH","M",7500.01m,10000,null,175),
        new(6,"PT",Start,null,"MH","M",10000.01m,null,null,200),
        new(7,"PT",Start,null,"MH","M",10000.01m,null,2,300),
        new(8,"PT",Start,null,"MH","F",0,25000,null,0),
        new(9,"PT",Start,null,"MH","F",25000.01m,null,null,200),
        new(10,"PT",Start,null,"MH","F",25000.01m,null,2,300),
        new(11,"LWF",Start,null,"MH",SpecialMonth:6,EmployeeAmount:25,EmployerAmount:75),
        new(12,"LWF",Start,null,"MH",SpecialMonth:12,EmployeeAmount:25,EmployerAmount:75)];
    private static PayInput Case(int month, decimal wage, string gender="M", int join=1, int? exit=null,
        decimal allowance=0, bool continuing=false, bool old=false, YearToDate? prior=null, params Correction[] corrections)
    {
        DateOnly date = new(month<4 ? 2027 : 2026,month,1);
        var parts = new List<PayPart>{ new(1,"BASIC","Wage",wage) };
        if (allowance>0) parts.Add(new(2,"HRA","Excluded",allowance));
        var days = Enumerable.Range(join,(exit ?? date.AddMonths(1).AddDays(-1).Day)-join+1)
            .Select(i => new WorkDay(date.AddDays(i-1),"MH","Present",0,[])).ToArray();
        var person = new Person(1,"TEST",gender,join == 1 ? Start : days[0].Date,
            30,[new(1,Start,parts.ToArray())],days,
            [new(1,"Verified",old?"Old":"New",old?150000:0,AnnualPt:old?2500:0)],
            [prior ?? new(0,0,0)],[],[],corrections,continuing?[new(new(2026,10,1))]:[],exit == null ? null : days[^1].Date);
        return new(date,date.AddMonths(1).AddDays(-1),2026,1,1,false,Policy,Rates,[person]);
    }

    private static PayResult Run(PayInput input)
    {
        var batch = PayrollMath.Calculate(input,new Dictionary<int,Masked> { [1]=new("****1234","****234F","****7777","****2222",null) });
        Assert.Equal(500,batch.AdminCharge);
        return Assert.Single(batch.Results);
    }

    private static PayResult Check(PayInput input,decimal gross,decimal basis,decimal pf,decimal esi,decimal pt,
        decimal lwf,decimal tds,decimal net,decimal epf,decimal eps,decimal employerEsi,decimal employerLwf,decimal edli)
    {
        var r = Run(input);
        decimal Sum(string code,string category = "Deduction") => r.Lines.Where(x => x.Category==category && x.Code==code).Sum(x=>x.Amount);
        Assert.Equal(gross,r.Gross);
        Assert.Equal(basis,r.AdminBase);
        Assert.Equal(pf,Sum("PF"));
        Assert.Equal(esi,Sum("ESI"));
        Assert.Equal(pt,Sum("PT"));
        Assert.Equal(lwf,Sum("LWF"));
        Assert.Equal(tds,r.Tds);
        Assert.Equal(net,r.Net);
        Assert.Equal(epf,Sum("EPF","Employer"));
        Assert.Equal(eps,Sum("EPS","Employer"));
        Assert.Equal(employerEsi,Sum("ESI","Employer"));
        Assert.Equal(employerLwf,Sum("LWF","Employer"));
        Assert.Equal(edli,Sum("EDLI","Employer"));
        Assert.Equal(r.Lines,Run(input).Lines);
        return r;
    }

    [Fact] public void P01_BelowCeiling()
        => Check(Case(6,9000),9000,9000,1080,68,175,25,0,7652,330,750,293,75,45);
    [Fact] public void P02_September()
    {
        var row = Assert.Single(Check(Case(9,20000),20000,17333.33m,2080,150,200,0,0,17570,636,1444,650,0,86.67m).Postings);
        Assert.Equal([16,14],row.Current.Segments.Select(s=>s.Days));
        Assert.Equal(1443.87m,decimal.Round(row.Current.EpsRaw,2));
    }
    [Fact] public void P03_EntryThreshold()
    {
        Check(Case(10,21000,"F"),21000,21000,2520,158,0,0,0,18322,771,1749,683,0,105);
        var above = Run(Case(10,21001,"F"));
        Assert.Equal(18481,above.Net);
        Assert.False(above.Postings[0].Current.Covered);
    }
    [Fact] public void P04_Continuation()
        => Check(Case(12,24000,"F",continuing:true),24000,24000,2880,180,0,25,0,20915,881,1999,780,75,120);
    [Fact] public void P05_AddBack()
    {
        var r = Check(Case(2,20000,"F",allowance:37000),57000,25000,3000,0,300,0,0,53700,917,2083,0,0,125);
        Assert.Equal(10000,r.Postings[0].Current.AddBack);
        Assert.Equal(30000,r.Postings[0].Current.Wages);
    }
    [Fact] public void P06_Joiner()
        => Assert.Equal(15,Check(Case(6,15000,join:16),7500,7500,900,57,0,25,0,6518,275,625,244,75,37.5m).Basis.PaidDays);
    [Fact] public void P07_ExitAndLoss()
    {
        var x = Case(2,22400,exit:14);
        x.People[0].Days[1] = new(new(2027,2,2),"MH","Present",.5m,[new(1,.5m,false)]);
        Assert.Equal(13.5m,Check(x,10800,10800,1296,0,300,0,0,9204,396,900,0,0,54).Basis.PaidDays);
    }
    [Fact] public void P08_Arrears()
    {
        var b = Run(Case(11,22000)).Basis;
        var fix = new Correction(4,"REV",4000,true,b.Month,b);
        var x = Case(12,26000,corrections:[fix]);
        var delta = Check(x,30000,28000,3360,0,200,25,0,26415,1027,2333,0,75,140).Postings[1];
        Assert.Equal(new Shares(360,110,250,15,0,0,0,0,0),delta.Delta);
        Assert.Throws<PayrollIssue>(()=>Run(Case(12,26000,corrections:[fix,fix])));
        Assert.Throws<PayrollIssue>(()=>Run(Case(12,26000,corrections:[fix with {RecoveryApproved=false}])));
    }
    [Fact] public void P09_NewRegime()
    {
        var r = Check(Case(1,150000,prior:new(1350000,113100,1800)),150000,25000,3000,0,200,0,12567,134233,917,2083,0,0,125);
        Assert.Equal((1725000m,145000m,5800m,150800m),(r.Tax.Taxable,r.Tax.SlabTax,r.Tax.Cess,r.Tax.AnnualTax));
        Assert.Equal(12567,Run(Case(2,150000,prior:new(1500000,125667,2000))).Tds);
        Assert.Equal(12566,Run(Case(3,150000,prior:new(1650000,138234,2300))).Tds);
    }
    [Fact] public void P10_OldRegime()
    {
        var r = Check(Case(1,150000,old:true,prior:new(1350000,227565,1800)),150000,25000,3000,0,200,0,25285,121515,917,2083,0,0,125);
        Assert.Equal((1597500m,291750m,11670m,303420m),(r.Tax.Taxable,r.Tax.SlabTax,r.Tax.Cess,r.Tax.AnnualTax));
    }
    [Fact] public void RejectIncompleteOrCompetingInputs()
    {
        var x = Case(9,20000);
        Assert.Throws<PayrollIssue>(()=>Run(x with { Rates=Rates[1..] }));
        Assert.Throws<PayrollIssue>(()=>Run(x with { Rates=[..Rates,Rates[0]] }));
        Assert.Throws<PayrollIssue>(()=>Run(x with { PeriodId=0 }));
        Assert.Throws<PayrollIssue>(()=>PayrollMath.Resolve([new(1,"A","Wage",10,2),new(2,"B","Other",50,1)]));
        x.People[0].Days[0] = new(x.Month,"MH","Absent",0,[]);
        Assert.Throws<PayrollIssue>(()=>Run(x));
    }

    [Fact] public void Administration_is_charged_once_per_establishment()
    {
        var input = Case(10,26000);
        var people = Enumerable.Range(1,5).Select(id=>input.People[0] with { EmployeeId=id }).ToArray();
        var ids = people.ToDictionary(p=>p.EmployeeId,_=>new Masked("****1234","****4567","****0000",null,null));
        var batch = PayrollMath.Calculate(input with {People=people},ids);
        Assert.Equal(625,batch.AdminCharge);
        Assert.Equal(125,PayrollMath.Calculate(input with {PriorBase=125000,AdminPaid=625},ids).AdminCharge);
    }

    [Fact] public void Esi_reassesses_at_boundary_and_leave_units_must_match()
    {
        var input = Case(10,24000);
        input.People[0] = input.People[0] with {CoverageHistory=[new(new(2026,9,1))]};
        Assert.False(Run(input).Postings[0].Current.Covered);
        input.People[0].Days[1] = new(new(2026,10,2),"MH","Leave",1,[new(2,.5m,false)]);
        Assert.Throws<PayrollIssue>(()=>Run(input));
    }

    [Fact] public void Export_blocks_duplicates_and_inconsistent_totals()
    {
        var p = Run(Case(6,9000));
        var row = new OutputRow(1,new(2026,6,1),new(2026,6,30),1,500,1,"TEST",1,
            System.Text.Json.JsonSerializer.Serialize(p),p.Net,p.Tds,null,null);
        Assert.Throws<PayrollIssue>(()=>PayrollFiles.Csv([row,row],"Bank"));
        Assert.Throws<PayrollIssue>(()=>PayrollFiles.Csv([row with {Net=0}],"PF"));
    }

    [Fact] public void Dated_salary_and_percentage_dependency_prorate_once()
    {
        var input = Case(6,10000);
        var salary = input.People[0].Salaries[0];
        input.People[0] = input.People[0] with { Salaries=[
            salary with { Ends=new(2026,6,15) },
            salary with { Id=2, Starts=new(2026,6,16),Parts=[new(1,"BASIC","Wage",12000),new(2,"DA","Wage",10,1)] }
        ]};
        Assert.Equal(11600,Run(input).Gross);
    }
}
