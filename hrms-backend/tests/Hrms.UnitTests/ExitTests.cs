using Hrms.Application.Features.Payroll;
using Hrms.Application.Features.Settlements;
using Hrms.Application.Features.Reports;

namespace Hrms.UnitTests;

public sealed class ExitTests
{
    private static readonly FinalInput Input = new(1,1,"E01",new(2020,1,1),"Permanent",new(2026,6,30),
        200,1,30,2.5m,1,false,5,1,6,15,26,2000000,15,15000,3);
    private static readonly SettlementEdit Edit = new(new byte[8],10000,30000,26000,1000,1000,300,500,"OK",true);

    [Fact] public void Settlement_keeps_salary_separate_and_rounds_service()
    {
        var r = Settlement.Calculate(Input,Edit,true);
        Assert.Equal(90000,r.Gratuity);
        Assert.Equal(2500,r.Encashment);
        Assert.Equal(89500,r.Net);
        Assert.Equal(5000,r.SalaryOutstanding);
        Assert.Equal(94500,r.TotalDue);
        Assert.Equal(105000,Settlement.Calculate(Input with {LastDay=new(2026,7,1)},Edit,true).Gratuity);
        var shortService = Input with {Joined=new(2022,1,1)};
        Assert.Throws<PayrollIssue>(()=>Settlement.Calculate(shortService,Edit,true));
        Assert.Equal(0,Settlement.Calculate(shortService,Edit with {Advances=0},true).Gratuity);
        Assert.Equal(2000000,Settlement.Calculate(Input,Edit with {GratuityWage=10000000},true).Gratuity);
    }

    [Fact] public void Exact_anniversary_fixed_term_and_review_gates()
    {
        var term = Input with {Joined=new(2025,7,1),EmploymentType="FixedTerm"};
        Assert.Equal(15000,Settlement.Calculate(term,Edit,true).Gratuity);
        Assert.Throws<PayrollIssue>(()=>Settlement.Calculate(term,Edit,false));
        Assert.Throws<PayrollIssue>(()=>Settlement.Calculate(term,Edit with {Assets=999999},true));
        Assert.Throws<PayrollIssue>(()=>Settlement.Calculate(term,Edit with {VerifiedService=false},true));
        Assert.Throws<PayrollIssue>(()=>Settlement.Calculate(term,Edit with {SalaryPaid=15001},true));
    }

    [Theory]
    [InlineData("=1+2")]
    [InlineData("\t +100")]
    [InlineData("\uFEFF@LOOKUP")]
    [InlineData("\r\n-2")]
    [InlineData("　＝9")]
    public void Prefixes_text_expressions(string text)
    {
        Assert.StartsWith("\"'",ReportCsv.Cell(text));
        Assert.DoesNotContain("\n",ReportCsv.Cell(text));
        Assert.Equal("\"-3.50\"",ReportCsv.Cell(-3.5m));
        Assert.Equal("\"a,\"\"b\"\"\"",ReportCsv.Cell("a,\"b\""));
    }
}
