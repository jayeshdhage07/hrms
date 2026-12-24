using Hrms.Application.Features.Payroll;

namespace Hrms.Application.Features.Settlements;

public sealed record FinalInput(int ExitId, int EmployeeId, string EmployeeCode, DateOnly Joined, string EmploymentType,
    DateOnly LastDay, decimal NoticeRecovery, int EarnedLeaveId, decimal LeaveDivisor, decimal Balance,
    int GratuityRuleId, bool Verified, int MinimumYears, int FixedYears, int ExtraMonths, int DaysEarned, int Divisor,
    decimal Ceiling, int ResultId, decimal SalaryNet, int PayrollRunId);
public sealed record SettlementEdit(byte[] RowVer, decimal SalaryPaid, decimal LeaveWage, decimal GratuityWage,
    decimal Advances, decimal Loans, decimal Assets, decimal TaxWithheld, string Authority, bool VerifiedService);
public sealed record SettlementResult(string EmployeeCode, DateOnly LastDay, int PayrollRunId, int ResultId,
    decimal SalaryNet, decimal SalaryPaid, decimal SalaryOutstanding, decimal LeaveDays, decimal Encashment,
    decimal ServiceYears, decimal Gratuity, decimal NoticeRecovery, decimal Advances, decimal Loans,
    decimal Assets, decimal TaxWithheld, decimal Net, decimal TotalDue, string Authority,
    decimal LeaveWage, decimal GratuityWage, decimal LeaveDivisor);
public sealed record SettlementView(int Id,string Stage,SettlementResult Result,byte[] RowVer,bool IsMaker);
public sealed record SettlementVersion(byte[] RowVer);
public interface ISettlements
{
    Task<Saved> Calculate(int actor,int id,SettlementEdit edit,bool development,CancellationToken ct);
    Task<Saved> Decide(int actor,int id,byte[] rowVer,string action,bool development,CancellationToken ct);
    Task<SettlementView> Read(int actor,int id,bool statement,CancellationToken ct);
}

public static class Settlement
{
    private static decimal Money(decimal value) => decimal.Round(value,2,MidpointRounding.AwayFromZero);
    public static SettlementResult Calculate(FinalInput s,SettlementEdit x,bool development)
    {
        if (!development && !s.Verified) throw new PayrollIssue("The gratuity rule needs verification.");
        if (!x.VerifiedService || s.EmploymentType is not ("Permanent" or "FixedTerm") ||
            s.LastDay<s.Joined || s.Divisor<=0 || s.LeaveDivisor<=0 || s.DaysEarned<=0 || s.MinimumYears<=0 ||
            s.FixedYears<=0 || s.Ceiling<=0 || s.ExtraMonths is <0 or >11 || s.Balance<0)
            throw new PayrollIssue("Review service eligibility, earned leave balance and settlement rules.");
        if (x.SalaryPaid>s.SalaryNet || x.GratuityWage<=0 || s.Balance>0 && x.LeaveWage<=0 ||
            string.IsNullOrWhiteSpace(x.Authority) || x.Authority.Length>100 ||
            new[]{x.Assets,x.Advances,x.Loans,x.SalaryPaid,x.TaxWithheld,x.GratuityWage,x.LeaveWage}
                .Any(n=>n is <0 or >=1000000000000 || Money(n)!=n))
            throw new PayrollIssue("Check verified wages, payments and recovery evidence.");

        // Include the last working day, then count completed service anniversaries.
        var end = s.LastDay.AddDays(1);
        int years = end.Year-s.Joined.Year;
        if (s.Joined.AddYears(years)>end) years--;
        var anniversary = s.Joined.AddYears(years);
        bool term = s.EmploymentType=="FixedTerm";
        decimal service = term
            ? years+(end.DayNumber-anniversary.DayNumber)/(decimal)(s.Joined.AddYears(years+1).DayNumber-anniversary.DayNumber)
            : years+(end>anniversary.AddMonths(s.ExtraMonths)?1:0);
        var gratuity = years<(term?s.FixedYears:s.MinimumYears) ? 0 :
            Math.Min(s.Ceiling,Money(x.GratuityWage*s.DaysEarned*service/s.Divisor));
        var encash = Money(s.Balance*x.LeaveWage/s.LeaveDivisor);
        var due = s.SalaryNet-x.SalaryPaid;
        var net = encash+gratuity-s.NoticeRecovery-x.Advances-x.Loans-x.Assets-x.TaxWithheld;
        if (net<0) throw new PayrollIssue("Recovery exceeds settlement proceeds. Review the recovery schedule.");
        return new(s.EmployeeCode,s.LastDay,s.PayrollRunId,s.ResultId,s.SalaryNet,x.SalaryPaid,due,s.Balance,encash,
            decimal.Round(service,6),gratuity,s.NoticeRecovery,x.Advances,x.Loans,x.Assets,x.TaxWithheld,
            net,net+due,x.Authority,x.LeaveWage,x.GratuityWage,s.LeaveDivisor);
    }

    public static byte[] Statement(SettlementView row)
    {
        var r = row.Result;
        var lines = new List<string>{
            FormattableString.Invariant($"Employee {r.EmployeeCode}    Last working day {r.LastDay:yyyy-MM-dd}"),
            $"Regular payroll #{r.PayrollRunId} / result #{r.ResultId} (separate payment)",
            FormattableString.Invariant($"Salary net {r.SalaryNet:0.00}    Paid {r.SalaryPaid:0.00}    Outstanding {r.SalaryOutstanding:0.00}"),
            "", "ADDITIONAL SETTLEMENT                                    INR"
        };
        void Line(string name,decimal amount) => lines.Add(FormattableString.Invariant($"{name,-40} {amount,18:0.00}"));
        Line($"Earned leave ({r.LeaveDays} days)",r.Encashment);
        Line($"Gratuity ({r.ServiceYears} years)",r.Gratuity);
        Line("Notice recovery",-r.NoticeRecovery);
        Line("Advances",-r.Advances);
        Line("Loans",-r.Loans);
        Line("Assets",-r.Assets);
        Line("Tax withheld",-r.TaxWithheld);
        Line("Settlement net",r.Net);
        lines.Add("");
        Line("Combined balance at calculation",r.TotalDue);
        lines.Add("Regular payroll is reconciled separately. Do not pay salary twice.");
        return PayrollFiles.Document($"FULL AND FINAL   #{row.Id}",null,lines);
    }
}
