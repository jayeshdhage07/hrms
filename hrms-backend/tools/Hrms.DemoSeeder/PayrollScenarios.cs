using Hrms.Application.Features;
using Hrms.Application.Features.Payroll;
using Hrms.Application.Features.Reports;
using Hrms.Application.Features.Settlements;
using Hrms.Infrastructure.Persistence;

namespace Hrms.DemoSeeder;

internal static partial class DemoSeeder
{
    private static async Task Salaries(IPayrollStore pay, Dictionary<int, Staff> staff, int maker, int checker,
        CancellationToken ct)
    {
        stage = "creating demo salary components and structures";
        ComponentEdit[] parts = [
            new("BASIC", "Basic", "Wage", true, true, true),
            new("DA", "Dearness allowance", "Wage", true, true, true),
            new("HRA", "House rent allowance", "Excluded", true, true, true),
            new("ALLOW", "Additional allowance", "Wage", true, true, true),
            new("TRAVEL", "Travel reimbursement", "Reimbursement", false, false, false),
            new("CANTEEN", "Canteen deduction", "Deduction", false, false, false)
        ];
        var codes = new List<int>();
        foreach (var component in parts)
        {
            PayrollValidation.Check(component);
            codes.Add((await pay.Component(maker, component, ct)).Id);
        }
        decimal[] bands = [15000, 20000, 30000, 45000, 80000, 150000];
        var structures = new List<int>();
        foreach (decimal amount in bands)
        {
            var edit = new StructureEdit($"Demo {amount:0}",
                [new(codes[0], amount * .5m), new(codes[1], amount * .1m), new(codes[2], amount * .3m),
                 new(codes[3], amount * .1m), new(codes[4], 250), new(codes[5], 100)]);
            PayrollValidation.Check(edit);
            structures.Add((await pay.Structure(maker, edit, ct)).Id);
        }
        foreach (var (n, person) in staff)
        {
            stage = $"assigning demo salary and declaration {n}";
            int band = n switch { >= 51 => 2, >= 48 => 0, 1 => 5, 2 or 3 or 4 or 5 => 4,
                8 => 0, 9 => 1, 15 or 16 => 2, _ => n % bands.Length };
            await pay.Salary(maker, new(person.Id, structures[band], June, n >= 51 ? November.AddDays(29) : null,
                "Capped", true, 0, "Assess", false, false, false, true, false), ct);
            var tax = band == 5 || band <= 3 && n % 2 == 0
                ? new TaxEdit(2026, "Old", Savings: 30000) : new TaxEdit(2026, "New");
            var declaration = await pay.SubmitFor(maker, person.Id, tax, ct);
            await pay.Review(n == 13 ? maker : checker, declaration.Id,
                new(declaration.RowVer, true, "Verified synthetic declaration"), ct);
        }
    }

    private static async Task<MemberRow[]> Runs(IPayrollStore pay, IDataKeys keys, Dictionary<int, Staff> staff,
        int maker, int checker, CancellationToken ct)
    {
        var service = new PayrollService(pay, keys, new(true, null));
        async Task<Saved> Run(DateOnly month, Func<int, bool> include, string target, int? arrearSource = null)
        {
            stage = $"preparing {month:yyyy-MM} demo run for {target}";
            var ids = staff.Where(p => include(p.Key)).Select(p => p.Value.Id).ToArray();
            var r = await pay.Draft(maker, new(month, month.AddDays(29), ids), ct);
            if (target == "Draft") return r;
            if (arrearSource.HasValue)
            {
                r = await pay.Adjust(maker, r.Id, new(r.RowVer, staff[8].Id, 1, "Demo confirmed unpaid day"), ct);
                r = await pay.Adjust(maker, r.Id, new(r.RowVer, staff[9].Id, SourceResultId: arrearSource,
                    Amount: 500, Reference: "DEMO-JUNE", RecoveryApproved: true), ct);
            }
            stage = $"calculating {month:yyyy-MM} demo run for {target}";
            r = await service.Calculate(maker, r.Id, new(r.RowVer), ct);
            if (target == "Calculated") return r;
            stage = $"approving {month:yyyy-MM} demo run for {target}";
            r = await pay.Approve(checker, r.Id, new(r.RowVer), true, ct);
            if (target == "Approved") return r;
            stage = $"locking and publishing {month:yyyy-MM}";
            r = await pay.Lock(checker, r.Id, new(r.RowVer), true, ct);
            return await pay.Publish(checker, r.Id, new(r.RowVer), true, ct);
        }

        var first = await Run(June, _ => true, "Locked");
        var source = (await pay.MemberPage(maker, first.Id, Page, ct)).Items.Single(x => x.EmployeeCode == "EMP009");
        var last = await Run(November, n => n <= 35 || n >= 51, "Locked", source.ResultId ?? throw new InvalidDataException());
        await Run(November, n => n is >= 36 and <= 40, "Approved");
        await Run(November, n => n is >= 41 and <= 45, "Calculated");
        await Run(November, n => n is >= 46 and <= 50, "Draft");
        await pay.SubmitFor(maker, staff[50].Id, new(2026, "New"), ct);
        stage = "checking run states and payroll downloads";
        var runs = (await pay.RunPage(checker, Page, ct)).Items;
        if (runs.Count(x => x.IsPublished && x.State == "Locked") != 2 ||
            !new[] { "Approved", "Calculated", "Draft" }.All(s => runs.Count(x => x.State == s) == 1)
            || runs.Any(r => r.IsMaker)) throw new InvalidDataException();
        foreach (string kind in new[] { "Bank", "PF", "ESI", "PT", "LWF", "Form138", "Form130" })
        {
            var rows = await pay.Output(checker, first.Id, kind, ct);
            if (rows.Length == 0 || PayrollFiles.Csv(rows, kind).Length < 100) throw new InvalidDataException();
        }
        Console.WriteLine("Verified five payroll runs, bank advice, four registers and two tax exports.");
        return (await pay.MemberPage(maker, last.Id, Page, ct)).Items.ToArray();
    }

    private static async Task Settlements(SqlStore store, Dictionary<int, Saved> exits, MemberRow[] locked,
        int hr, int maker, int checker, CancellationToken ct)
    {
        foreach (var (n, x) in exits)
        {
            stage = $"preparing full and final settlement {n}";
            var salary = locked.Single(m => m.EmployeeCode == $"FN{n - 50:000}").Net!.Value;
            var edit = new SettlementEdit(x.RowVer, salary, 30000, 21000, n == 53 ? 500 : 0,
                n == 54 ? 1250 : 0, n == 55 ? 750 : 0, 0, $"DEMO-{n}", true);
            var s = await store.Calculate(maker, x.Id, edit, true, ct);
            var view = await store.Read(checker, s.Id, false, ct);
            if (view.IsMaker || view.Result.Gratuity <= 0 || view.Result.Encashment <= 0)
                throw new InvalidDataException();
            if (n == 53) continue;
            s = await store.Decide(checker, s.Id, s.RowVer, "Approve", true, ct);
            if (n == 54) continue;
            await store.Decide(checker, s.Id, s.RowVer, "Publish", true, ct);
            await store.DecideExit(hr, x.Id, "Close", null, new(x.RowVer, Note: "Demo receipt FN005"), ct);
            CheckPdf(Settlement.Statement(await store.Read(checker, s.Id, true, ct)));
        }
        Console.WriteLine("Verified settlement calculations, approval, publication and a PDF statement.");
    }

    // Only called inside the rollback preview. Keep the committed runs available for UI practice.
    private static async Task TryNextSteps(SqlStore store, IDataKeys keys, int maker, int checker, CancellationToken ct)
    {
        stage = "previewing the remaining November transitions";
        var runs = (await store.RunPage(checker, Page, ct)).Items;
        var approved = runs.Single(r => r.State == "Approved");
        await store.Lock(checker, approved.Id, new(approved.RowVer), true, ct);
        var pending = (await store.TaxPage(checker, Page, ct)).Items.Single(d => d.Status == "Submitted");
        await store.Review(checker, pending.Id, new(pending.RowVer, true, "Demo review"), ct);
        var payroll = new PayrollService(store, keys, new(true, null));
        foreach (var state in new[] { "Calculated", "Draft" })
        {
            var row = runs.Single(r => r.State == state);
            var revision = await payroll.Calculate(maker, row.Id, new(row.RowVer), ct);
            var approval = await store.Approve(checker, row.Id, new(revision.RowVer), true, ct);
            await store.Lock(checker, row.Id, new(approval.RowVer), true, ct);
        }
        Console.WriteLine("Preview also verified declaration review and locking all three unfinished November runs.");
    }

    private static void CheckPdf(byte[] content)
    {
        if (!content.AsSpan().StartsWith("%PDF-"u8)) throw new InvalidDataException();
    }

    private static async Task VerifyOutputs(SqlStore store, Dictionary<int, int> actors, CancellationToken ct)
    {
        stage = "checking employee payslip scope and PDF downloads";
        foreach (int n in Enumerable.Range(8, 5))
        {
            var slips = await store.PayslipPage(actors[n], Page, ct);
            if (slips.Total != 2 || slips.Items.Any(x => x.EmployeeCode != $"EMP{n:000}")) throw new InvalidDataException();
            foreach (var slip in slips.Items)
                CheckPdf(PayrollFiles.Pdf((await store.Output(actors[n], slip.Id, "Pdf", ct)).Single()));
        }
        stage = "checking role dashboards and exit stages";
        foreach (int n in new[] { 6, 7, 13, 2, 8 })
            if ((await store.Dashboard(actors[n], ct)).Length == 0) throw new InvalidDataException();
        var rows = (await store.Separation(actors[6], null, Page, ct)).Items;
        if (rows.Count(x => x.Stage == "Submitted") != 2 || rows.Count(x => x.Stage == "Withdrawn") != 1 ||
            rows.Count(x => x.Pending > 0) != 2 || rows.Count(x => x.Stage == "Closed") != 1 ||
            rows.Count(x => x.Stage == "Notice" && x.Pending == 0 && x.SettlementId == null) != 2)
            throw new InvalidDataException();
        var dates = new ReportQuery { FromDate = November, ToDate = November.AddDays(29) };
        foreach (string kind in new[] { "headcount", "attrition", "attendance", "payroll" })
        {
            stage = $"checking November {kind} report";
            int actor = actors[kind == "payroll" ? 7 : 6];
            var export = await store.Report(actor, kind, dates, true, ct);
            if (export.Total == 0 || ReportCsv.Write(kind, export.Items).Length < 50 ||
                kind == "attrition" && export.Items.Sum(x => x.Departed) != 5 ||
                kind == "payroll" && export.Items.Sum(x => x.Net) <= 0) throw new InvalidDataException();
        }
        Console.WriteLine("Verified 10 employee PDFs, 10 exit cases, five dashboard views and four report CSVs.");
    }
}
