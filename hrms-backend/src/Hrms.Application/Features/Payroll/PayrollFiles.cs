using System.Globalization;
using System.Text;
using System.Text.Json;

namespace Hrms.Application.Features.Payroll;

public static class PayrollFiles
{
    private static PayResult Read(OutputRow row)
    {
        var result = JsonSerializer.Deserialize<PayResult>(row.Result)!;
        if (row.EmployeeId != result.EmployeeId || row.Net != result.Net || row.Tds != result.Tds ||
            result.Net != result.Lines.Sum(l=>l.Category switch
            {
                "Deduction" => -l.Amount, "Employer" => 0, _ => l.Amount
            })) throw new PayrollIssue("Locked lines do not reconcile.");
        return result;
    }

    private static string Field(object? value)
    {
        string text = value switch
        {
            DateTime d => d.ToString("yyyy-MM-dd",CultureInfo.InvariantCulture),
            DateOnly d => d.ToString("yyyy-MM-dd",CultureInfo.InvariantCulture),
            decimal n => n.ToString("0.00",CultureInfo.InvariantCulture),
            _ => Convert.ToString(value,CultureInfo.InvariantCulture) ?? ""
        };
        if (value is string && text.TrimStart() is [ '=' or '+' or '-' or '@', .. ]) text = "'"+text;
        return "\"" + text.Replace("\"","\"\"").Replace("\r"," ").Replace("\n"," ") + "\"";
    }

    public static byte[] Csv(OutputRow[] rows,string kind)
    {
        if (rows.Length == 0 || rows.DistinctBy(x=>(x.Month,x.EmployeeId)).Count()!=rows.Length)
            throw new PayrollIssue("Invalid or duplicate payroll records.");
        var csv = new StringBuilder("\uFEFF");
        void Write(params object?[] cells) => csv.AppendLine(string.Join(",",cells.Select(Field)));
        var data = rows.Select(row=>(Row:row, Pay:Read(row))).ToArray();
        if (kind=="Bank")
        {
            Write("Payment date","Reference","Employee","Account (masked)","Net INR");
            foreach (var (r,p) in data)
            {
                if (p.Identifiers.Bank.Length<5) throw new PayrollIssue("Missing account.");
                Write(r.PaymentDate,$"PAY-{r.RunId}-{r.ResultId}",r.EmployeeCode,p.Identifiers.Bank,p.Net);
            }
            Write("","Total","","",rows.Sum(x=>x.Net));
        }
        else if (kind=="Form138")
        {
            Write("Employer","Masked TAN","Employee","Masked PAN","Tax year start","Quarter","Payment","Deduction","Run",
                "Salary","Taxable pay","TDS","Challan","Deposit date","Allocated","Unallocated","Annual projection","Regime");
            foreach (var (r,p) in data)
            {
                var m = r.PaymentDate;
                Write(p.Employer,p.Identifiers.Tan,r.EmployeeCode,p.Identifiers.Pan,m.Month<4?m.Year-1:m.Year,
                    (m.Month+8)%12/3+1,m,m,r.RunId,p.Gross,p.TaxablePay,p.Tds,r.Challan,r.Deposited,
                    r.Deposited!=null?p.Tds:0,r.Deposited==null?p.Tds:0,p.Tax.AnnualSalary,p.Tax.Proof.Regime);
            }
        }
        else if (kind=="Form130")
        {
            Write("Employer","Masked TAN","Employee","Masked PAN","Through","Salary","Earnings breakdown","Taxable pay",
                "Prior salary","Prior tax","Other income","Regime","Exemptions","Standard","Savings allowed","Other deductions",
                "PT","Future projection","Taxable","Slab","Rebate","Cess","Relief","Annual tax","TDS","Deposited","Pending");
            foreach (var group in data.GroupBy(x=>x.Row.EmployeeId))
            {
                var (r,p) = group.Last();
                var t = p.Tax;
                var d = t.Proof;
                var breakdown = group.SelectMany(x=>x.Pay.Lines).Where(x=>x.Category=="Earning").GroupBy(x=>x.Code)
                    .Select(x=>FormattableString.Invariant($"{x.Key} {x.Sum(y=>y.Amount):0.00}"));
                Write(p.Employer,p.Identifiers.Tan,r.EmployeeCode,p.Identifiers.Pan,r.PaymentDate,group.Sum(x=>x.Pay.Gross),
                    string.Join(" | ",breakdown),group.Sum(x=>x.Pay.TaxablePay),d.PreviousIncome,d.PreviousTds,d.OtherIncome,
                    d.Regime,d.Exemptions,t.Standard,Math.Min(d.Savings,p.Basis.Policy.SavingsLimit),d.OtherDeductions,
                    t.PtDeduction,t.Future,t.Taxable,t.SlabTax,t.Rebate,t.Cess,d.Relief,t.AnnualTax,group.Sum(x=>x.Pay.Tds),
                    group.Where(x=>x.Row.Deposited!=null).Sum(x=>x.Pay.Tds),group.Where(x=>x.Row.Deposited==null).Sum(x=>x.Pay.Tds));
            }
        }
        else
        {
            string[] header = kind switch
            {
                "PF" => ["UAN","Mode","PF base change","EPS base change","EDLI base change","PF","VPF","EPF","EPS","EDLI","Admin once per run","Rate IDs"],
                "ESI" => ["ESI number","Covered","Base change","Employee","Employer","Rate ID"],
                "PT" => ["State","Category","Salary","Exempt","Slab ID","PT"],
                "LWF" => ["State","On register","Eligible","Reference date","Rule ID","Employee","Employer"],
                _ => throw new RequestFailure(400)
            };
            Write(["Employee","Run","Month","Source","Adjustment","Paid days",..header]);
            bool first = true;
            foreach (var (r,p) in data)
            foreach (var z in p.Postings)
            {
                var a = z.Current;
                var old = z.Original;
                var v = z.Delta;
                var b = z.Reference == null ? p.Basis : p.Corrections.Single(x=>x.Reference==z.Reference).Original;
                object?[] values = kind switch
                {
                    "PF" => [p.Identifiers.Uan,b.Coverage.PfMode,a.PfBase-(old?.PfBase??0),a.PensionBase-(old?.PensionBase??0),
                        a.EdliBase-(old?.EdliBase??0),v.Pf,old==null?b.Coverage.Vpf:0,v.Epf,v.Eps,v.Edli,first?r.AdminCharge:0,
                        string.Join("/",a.Segments.Select(x=>x.RuleId))],
                    "ESI" => [p.Identifiers.Esi,a.Covered,a.EsiBase-(old?.EsiBase??0),v.Esi,v.EmployerEsi,a.EsiRule],
                    "PT" => ["MH",b.Gender,a.PtSalary,b.Coverage.PtExempt,a.PtRule,v.Pt],
                    _ => ["MH",b.OnRegister,b.Coverage.Lwf,z.SourceMonth.AddMonths(1).AddDays(-1),a.LwfRule,v.Lwf,v.EmployerLwf]
                };
                Write([r.EmployeeCode,r.RunId,r.Month,z.SourceMonth,z.Reference,z.PaidDays,..values]);
                first = false;
            }
        }
        return Encoding.UTF8.GetBytes(csv.ToString());
    }

    public static byte[] Pdf(OutputRow row)
    {
        var p = Read(row);
        var body = new List<string>
        {
            $"Employee   {row.EmployeeCode}      PAN   {p.Identifiers.Pan}     Account   {p.Identifiers.Bank}",
            FormattableString.Invariant($"Payment    {row.PaymentDate:yyyy-MM-dd}      Paid days {p.Basis.PaidDays:0.##}      LOP {p.Unpaid:0.##}"),
            "", "CATEGORY           COMPONENT                 SOURCE             INR"
        };
        foreach (var item in p.Lines.Where(x=>x.Category!="Employer" && x.Amount!=0))
            body.Add(FormattableString.Invariant($"{item.Category,-18} {item.Code,-25} {item.SourceMonth:yyyy-MM} {item.Amount,15:0.00}"));
        body.Add("");
        body.Add(FormattableString.Invariant($"Gross INR {p.Gross:0.00}             NET PAY INR {p.Net:0.00}"));
        body.Add("");
        body.Add("Employer contributions (outside net pay)");
        foreach (var item in p.Lines.Where(x=>x.Category=="Employer" && x.Amount!=0))
            body.Add(FormattableString.Invariant($"{item.Category,-18} {item.Code,-25} {item.SourceMonth:yyyy-MM} {item.Amount,15:0.00}"));
        return Document(FormattableString.Invariant($"PAYSLIP    {row.Month:MMMM yyyy}     Run {row.RunId} / v{row.Revision}"),p.Employer,body);
    }

    // Fixed-width ASCII content keeps PDF stream lengths and cross-reference byte offsets exact.
    private static byte[] Document(string title,string? company,List<string> lines)
    {
        static string Escape(string text) => new string(text.Select(c=>c is >= ' ' and <= '~'?c:'*').Take(84).ToArray())
            .Replace("\\","\\\\").Replace("(","\\(").Replace(")","\\)");
        var pages = lines.Chunk(42).ToArray();
        var objects = new List<string> {
            "<< /Type /Catalog /Pages 2 0 R >>",
            $"<< /Type /Pages /Count {pages.Length} /Kids [{string.Join(" ",pages.Select((_,i)=>$"{4+i*2} 0 R"))}] >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>" };
        foreach (var (index,page) in pages.Index())
        {
            var stream = $"BT /F1 16 Tf 42 785 Td ({Escape(title)}) Tj /F1 10 Tf 16 TL 0 -28 Td ({Escape(company??"HRMS")}) Tj T* T*\n"
                + string.Concat(page.Select(l=>$"({Escape(l)}) Tj T*\n")) + $"ET\nBT /F1 9 Tf 42 32 Td (Confidential     {index+1} / {pages.Length}) Tj ET\n";
            objects.Add($"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 3 0 R >> >> /Contents {objects.Count+2} 0 R >>");
            objects.Add($"<< /Length {stream.Length} >>\nstream\n{stream}endstream");
        }
        var doc = new StringBuilder("%PDF-1.4\n");
        var offsets = new StringBuilder($"xref\n0 {objects.Count+1}\n0000000000 65535 f \n");
        foreach (var (i,obj) in objects.Index())
        {
            offsets.Append($"{doc.Length:D10} 00000 n \n");
            doc.Append($"{i+1} 0 obj\n{obj}\nendobj\n");
        }
        int start = doc.Length;
        doc.Append(offsets).Append($"trailer\n<< /Size {objects.Count+1} /Root 1 0 R >>\nstartxref\n{start}\n%%EOF\n");
        return Encoding.ASCII.GetBytes(doc.ToString());
    }
}
