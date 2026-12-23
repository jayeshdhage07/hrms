namespace Hrms.Application.Features.Payroll;

public static partial class PayrollMath
{
    public static Dictionary<int,decimal> Resolve(PayPart[] parts)
    {
        var result = new Dictionary<int,decimal>();
        var visiting = new HashSet<int>();
        decimal Visit(int id)
        {
            if (result.TryGetValue(id,out var amount)) return amount;
            if (!visiting.Add(id)) throw new PayrollIssue("Circular salary formula.");
            var part = One(parts.Where(x => x.Id == id), "Missing or duplicate salary component.");
            result[id] = part.BaseId is int parent ? Visit(parent)*part.Amount/100 : part.Amount;
            return result[id];
        }
        foreach (var part in parts) Visit(part.Id);
        return result;
    }

    private static decimal Unpaid(WorkDay day)
    {
        if (day.State != "MH") throw new PayrollIssue("Only Maharashtra payroll is configured.");
        int used = 0;
        foreach (var part in day.Leave)
        {
            if ((used & part.Slots) != 0 || part.Slots is < 1 or > 3 || part.Units != (part.Slots == 3 ? 1 : .5m))
                throw new PayrollIssue("Leave sessions overlap or are invalid.");
            used |= part.Slots;
        }
        if (day.Leave.Sum(x => x.Units) != day.LeaveDays)
            throw new PayrollIssue("Approved leave differs from the locked attendance.");
        return day.Leave.Where(x => !x.IsPaid).Sum(x => x.Units);
    }

    public static Batch Calculate(PayInput input, IReadOnlyDictionary<int,Masked> masks)
    {
        if (input.PeriodId <= 0 || input.People.Length == 0 || input.Month.Day != 1 ||
            input.PaymentDate < input.Month || input.PaymentDate >= input.Month.AddMonths(1))
            throw new PayrollIssue("Check the locked period and payment date.");
        var results = input.People.Select(p => Employee(input,p,masks[p.EmployeeId])).ToArray();
        var basis = input.PriorBase + results.Sum(r => r.AdminBase);
        var total = basis == 0 ? 0 : Math.Max(input.Policy.AdminMinimum,Money(basis*input.Policy.Admin/100));
        if (total < input.AdminPaid) throw new PayrollIssue("Check prior administration charges.");
        return new(results,total-input.AdminPaid);
    }

    private static PayResult Employee(PayInput input, Person p, Masked mask)
    {
        int divisor = Days(input.Month);
        var expected = Enumerable.Range(0,divisor).Select(input.Month.AddDays)
            .Where(d => d >= p.Joined && !(d > p.Exited)).ToArray();
        if (expected.Length == 0 || !expected.SequenceEqual(p.Days.Select(d => d.Date)))
            throw new PayrollIssue("Attendance does not match the service dates.");
        var missing = p.Days.Sum(d => d.Status switch { "Absent" => 1m, "Partial absence" => .5m, _ => 0 });
        if (missing > 0 && (p.ConfirmedUnpaid == null || string.IsNullOrWhiteSpace(p.Resolution)) ||
            p.ConfirmedUnpaid > missing || p.ConfirmedUnpaid < 0)
            throw new PayrollIssue("Resolve all unexplained absences. Confirm the unpaid portion and give a reason.");
        var unresolved = p.ConfirmedUnpaid ?? 0;
        if (unresolved > 0 && unresolved < missing && p.Salaries.Length > 1)
            throw new PayrollIssue("Resolve dated absences before a split salary calculation.");
        var groups = p.Days.GroupBy(d => One(p.Salaries.Where(s => s.Starts <= d.Date && !(s.Ends < d.Date)),
            "Check for missing or overlapping salary assignments.")).ToArray();
        var first = groups[0].Key;
        var totals = new Dictionary<int,(PayPart Part, decimal Amount)>();
        decimal paid = 0, entry = 0, regular = 0;
        foreach (var group in groups)
        {
            var s = group.Key;
            if (s with { Parts = first.Parts, Id = first.Id, Starts = first.Starts, Ends = first.Ends } != first)
                throw new PayrollIssue("Mid-month statutory membership changes require review.");
            var units = group.Count()-group.Sum(Unpaid);
            var absent = group.Sum(d => d.Status switch { "Absent" => 1m, "Partial absence" => .5m, _ => 0 });
            units -= Math.Min(absent,unresolved);
            unresolved -= Math.Min(absent,unresolved);
            if (units < 0) throw new PayrollIssue("Unpaid time exceeds service.");
            paid += units;
            var values = Resolve(s.Parts);
            if (s == first)
                entry = s.Parts.Where(x => x.Kind is "Wage" or "Excluded").Sum(x => values[x.Id]);
            regular = s.Parts.Where(x => x.Taxable && x.Kind != "Deduction").Sum(x => Money(values[x.Id]));
            foreach (var item in s.Parts)
            {
                var portion = item.Prorate ? values[item.Id]*units/divisor : values[item.Id]*group.Count()/expected.Length;
                totals[item.Id] = (item,totals.GetValueOrDefault(item.Id).Amount + portion);
            }
        }

        var lines = new List<PayLine>();
        decimal included = 0, excluded = 0, ptSalary = 0, taxable = 0;
        foreach (var (part,raw) in totals.Values)
        {
            decimal amount = Money(raw);
            if (part.Kind == "Wage") included += amount;
            if (part.Kind == "Excluded") excluded += amount;
            if (part.Taxable && part.Kind != "Deduction") taxable += amount;
            if (part.PtIncluded && part.Kind != "Deduction") ptSalary += amount;
            lines.Add(new(part.Kind is "Reimbursement" or "Deduction" ? part.Kind : "Earning",part.Code,amount,input.Month));
        }
        var b = new Basis(input.Month,input.Policy,input.Rates,p.Gender,p.Prior.Single().Pt,first,
            included,excluded,ptSalary,entry,expected[^1].Day == divisor,paid);
        var starts = input.Policy.EsiPeriodStarts;
        if (starts.Length == 0 || starts.Any(m=>m is <1 or >12) || starts.Distinct().Count()!=starts.Length)
            throw new PayrollIssue("Check the configured ESI periods.");
        var boundary = starts.Select(m=>new DateOnly(input.Month.Year-(m>input.Month.Month ? 1 : 0),m,1)).Max();
        if (first.EsiMode=="Continue" && first.Starts<boundary)
            throw new PayrollIssue("Reassess ESI at the contribution period boundary.");
        bool continuing = p.CoverageHistory.Any(x=>x.Month>=boundary && x.Month<input.Month);
        if (continuing && first.EsiMode=="Excluded")
            throw new PayrollIssue("The employee has ESI coverage in this contribution period.");
        if (continuing) b = b with { Coverage=first with { EsiMode="Continue" } };
        var social = Assess(b);
        if (first.PfMode != "Excluded" && mask.Uan == null || social.Covered && mask.Esi == null)
            throw new PayrollIssue("Required UAN or ESI identifier missing.");
        var postings = new List<Posting> { new(input.Month,paid,null,social,null,social.Amounts) };
        var seen = new HashSet<int>();
        foreach (var x in p.Adjustments)
        {
            if (!seen.Add(x.SourceResultId) || x.SourceMonth >= input.Month || x.SourceMonth != x.Original.Month || x.Amount <= 0)
                throw new PayrollIssue("Duplicate or invalid arrears source.");
            lines.Add(new("Earning","Arrears",x.Amount,x.SourceMonth));
            taxable += x.Amount;
            postings.Add(Arrears(x));
        }
        foreach (var posting in postings)
        {
            void Share(string code, decimal value, bool employer = false) =>
                lines.Add(new(employer ? "Employer" : "Deduction",code,value,posting.SourceMonth));
            var a = posting.Delta;
            Share("PF",a.Pf);
            Share("ESI",a.Esi);
            Share("PT",a.Pt);
            Share("LWF",a.Lwf);
            Share("EPF",a.Epf,true);
            Share("EPS",a.Eps,true);
            Share("EDLI",a.Edli,true);
            Share("ESI",a.EmployerEsi,true);
            Share("LWF",a.EmployerLwf,true);
        }
        var pt = postings.Sum(x => x.Delta.Pt);
        var tax = Project(input,p,taxable,regular,pt);
        if (first.Vpf > 0) lines.Add(new("Deduction","VPF",first.Vpf,input.Month));
        lines.Add(new("Deduction","TDS",tax.Tds,input.Month));
        decimal Sum(string type) => lines.Where(x => x.Category == type).Sum(x => x.Amount);
        var gross = Sum("Earning");
        var deductions = Sum("Deduction");
        var net = gross + Sum("Reimbursement") - deductions;
        var wages = postings.Sum(x => x.Current.Wages - (x.Original?.Wages ?? 0));
        if (net < 0 || deductions > wages*input.Policy.DeductionLimit/100)
            throw new PayrollIssue("Negative net or deduction limit exceeded. Review the recovery schedule.");
        return new(p.EmployeeId,input.Employer,mask,gross,net,taxable,tax.Tds,pt,
            postings.Sum(x => x.Current.PfBase - (x.Original?.PfBase ?? 0)),expected.Length-paid,b,tax,
            postings.ToArray(),lines.ToArray(),p.Adjustments);
    }
}
