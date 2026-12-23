namespace Hrms.Application.Features.Payroll;

public static partial class PayrollMath
{
    private static Projection Project(PayInput input, Person p, decimal taxablePay, decimal regular, decimal pt)
    {
        var d = One(p.Declarations, "One reviewed declaration required for the tax year.");
        if (d.Status != "Verified" || d.Regime is not ("New" or "Old"))
            throw new PayrollIssue("Verify the tax declaration first.");
        var policy = input.Policy;
        var ytd = p.Prior.Single();
        var old = d.Regime == "Old";
        if (p.Age <= 0 || old && p.Age >= policy.OldAgeBoundary)
            throw new PayrollIssue("Age-specific tax rules need review.");
        if (!old && (d.Savings + d.AnnualPt + d.OtherDeductions + d.Exemptions) > 0)
            throw new PayrollIssue("Check regime-specific deductions.");
        var tax = old ? policy.Old : policy.New;
        int left = (3 - input.PaymentDate.Month + 12) % 12;
        if (p.Exited is DateOnly exit)
            left = Math.Max(0, Math.Min(left, (exit.Year-input.Month.Year)*12 + exit.Month-input.Month.Month));
        var future = left == 0 ? 0 : d.FutureSalary ?? regular * left;
        var salary = d.PreviousIncome + ytd.Income + taxablePay + future;
        var standard = Math.Min(tax.Standard, Math.Max(0, salary - d.Exemptions));
        var ptDeduction = old ? Math.Min(policy.PtLimit, left == 0 ? ytd.Pt + pt : d.AnnualPt) : 0;
        var taxable = Math.Max(0, salary - standard - ptDeduction - Math.Min(d.Savings,policy.SavingsLimit)
            - d.OtherDeductions - d.Exemptions + d.OtherIncome);
        taxable = Whole(taxable / 10) * 10;
        if (taxable > policy.SurchargeThreshold) throw new PayrollIssue("Surcharge review required.");
        decimal slab = 0;
        var bands = tax.Bands;
        if (bands.Length == 0 || bands[0][0] != 0) throw new PayrollIssue("Missing tax bands.");
        for (int i=0; i<bands.Length; i++)
        {
            if (bands[i].Length != 2 || bands[i][1] is < 0 or > 100 || i>0 && bands[i][0] <= bands[i-1][0])
                throw new PayrollIssue("Invalid tax bands.");
            var top = i+1 < bands.Length ? Math.Min(bands[i+1][0],taxable) : taxable;
            slab += Math.Max(0,top-bands[i][0]) * bands[i][1] / 100;
        }
        var rebate = taxable <= tax.RebateLimit ? Math.Min(tax.Rebate,slab)
            : tax.Marginal ? Math.Max(0,slab - (taxable-tax.RebateLimit)) : 0;
        var cess = (slab-rebate)*policy.Cess/100;
        var annual = Whole((slab-rebate+cess-d.Relief)/10)*10;
        var pending = annual - ytd.Tax - d.PreviousTds;
        if (pending < 0) throw new PayrollIssue("Excess tax credits need review.");
        return new(d,ytd,future,salary,standard,ptDeduction,taxable,slab,rebate,cess,annual,left+1,
            Math.Min(pending,Whole(pending/(left+1))));
    }
}
