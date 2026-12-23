namespace Hrms.Application.Features.Payroll;

public static partial class PayrollMath
{
    private static decimal Money(decimal value) => decimal.Round(value, 2, MidpointRounding.AwayFromZero);
    private static decimal Whole(decimal value) => decimal.Round(value, 0, MidpointRounding.AwayFromZero);
    private static decimal Required(decimal? value) => value is >= 0 ? value.Value :
        throw new PayrollIssue("A statutory rate is missing or negative.");
    private static int Days(DateOnly month) => DateTime.DaysInMonth(month.Year, month.Month);
    private static T One<T>(IEnumerable<T> values, string issue)
    {
        var rows = values.Take(2).ToArray();
        return rows.Length == 1 ? rows[0] : throw new PayrollIssue(issue);
    }

    private static Rate Find(Basis b, string code, DateOnly day)
    {
        var matches = b.Rates.Where(r => r.Code == code && day >= r.Starts && !(day > r.Ends)
            && r.State == (code is "PT" or "LWF" ? "MH" : null)
            && (code != "PT" || (r.Gender == b.Gender && r.LowerBound <= b.PtSalary && !(b.PtSalary > r.UpperBound))));
        var specific = matches.Where(r => r.SpecialMonth == day.Month).ToArray();
        return One(specific.Length > 0 || code == "LWF" ? specific : matches.Where(r => r.SpecialMonth == null),
            $"Missing or competing {code} rate. Check dates, category and slab.");
    }

    private static Assessment Assess(Basis b, bool? preserveEsi = null)
    {
        var c = b.Coverage;
        var rules = b.Policy;
        int count = Days(b.Month);
        var end = b.Month.AddDays(count - 1);
        var dates = Enumerable.Range(0,count).Select(b.Month.AddDays).ToArray();
        var rates = dates.Select(day => Find(b,"PF",day)).GroupBy(r => r).ToArray();
        var esi = One(dates.Select(d => Find(b,"ESI",d)).Distinct(),
            "A mid-month ESI change needs review.");
        var pt = c.PtExempt ? null : Find(b,"PT",end);
        var lwf = c.Lwf && b.OnRegister && rules.LwfMonths.Contains(end.Month) ? Find(b,"LWF",end) : null;

        // Employer PF participates once in the wage definition. Stop only at a rounded fixed point.
        var seen = new HashSet<decimal>();
        decimal employer = 0;
        while (seen.Add(employer) && seen.Count <= 64)
        {
            var excluded = b.Excluded + employer;
            var add = Money(Math.Max(0, excluded - (b.Included + excluded) * rules.WageFloor / 100));
            var wages = b.Included + add;
            decimal capped = 0;
            var segments = new List<Segment>();
            foreach (var group in rates)
            {
                var r = group.Key;
                var cap = Required(r.WageCeiling);
                var covered = c.PfMode == "Excluded" ? 0 : wages;
                var limited = Math.Min(covered, cap);
                capped += limited * group.Count() / count;
                var amount = (c.PfMode == "Actual" ? covered : limited) * group.Count() / count;
                segments.Add(new(r.Id, group.Count(), cap, amount, amount * Required(r.EmployeePercent) / 100,
                    amount * Required(r.EmployerPercent) / 100));
            }
            var next = Whole(segments.Sum(x => x.EmployerRaw));
            if (next != employer) { employer = next; continue; }
            var pension = c.Pension ? capped : 0;
            var raw = pension * rules.Eps / 100;
            var eps = Whole(raw);
            if (eps > employer) throw new PayrollIssue("EPS exceeds employer PF.");
            var limit = c.Disability ? rules.DisabilityCeiling : Required(esi.WageCeiling);
            var active = preserveEsi ?? (c.EsiMode == "Continue" || c.EsiMode == "Assess" && b.EntryWages <= limit);
            var basis = active ? wages : 0;
            var ee = c.ExemptEmployee ? 0 : basis * Required(esi.EmployeePercent) / 100;
            var er = c.ExemptEmployer ? 0 : basis * Required(esi.EmployerPercent) / 100;
            var shares = new Shares(Whole(segments.Sum(x => x.EmployeeRaw)), employer - eps, eps,
                Money(capped * rules.Edli / 100), decimal.Ceiling(ee), decimal.Ceiling(er),
                pt == null ? 0 : Math.Min(Required(pt.EmployeeAmount), Math.Max(0, rules.PtLimit - b.PriorPt)),
                lwf == null ? 0 : Required(lwf.EmployeeAmount), lwf == null ? 0 : Required(lwf.EmployerAmount));
            return new(wages, add, Money(segments.Sum(x => x.Base)), Money(pension), Money(capped), basis, active,
                b.PtSalary, pt?.Id, lwf?.Id, esi.Id, segments.ToArray(), raw, ee, er, shares);
        }
        throw new PayrollIssue("PF and the wage add-back do not reconcile.");
    }

    private static Posting Arrears(Correction x)
    {
        var b = x.Original;
        var prior = Assess(b);
        var corrected = Assess(b with { Included = b.Included + x.Amount, PtSalary = b.PtSalary + x.Amount }, prior.Covered);
        var a = prior.Amounts;
        var z = corrected.Amounts;
        var delta = new Shares(z.Pf-a.Pf,z.Epf-a.Epf,z.Eps-a.Eps,z.Edli-a.Edli,z.Esi-a.Esi,
            z.EmployerEsi-a.EmployerEsi,z.Pt-a.Pt,0,0);
        var recovery = delta.Pf + delta.Esi + delta.Pt;
        if (recovery > x.Amount || recovery > 0 && !x.RecoveryApproved)
            throw new PayrollIssue("Check the recovery authority and the arrears amount.");
        return new(b.Month,b.PaidDays,x.Reference,corrected,prior,delta);
    }
}
