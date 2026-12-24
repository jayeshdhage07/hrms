using System.Globalization;
using System.Text;

namespace Hrms.Application.Features.Reports;

public sealed record Card(string Label,decimal? Value,string Link,string Unit,string Series);
public sealed record ReportRow(string Label,string? Department,DateTime AsOf,int? Opening,int? Joined,int? Departed,
    int? Closing,decimal? Attrition,string? Status,int? MinutesWorked,decimal? LeaveDays,decimal? Gross,decimal? Tds,decimal? Net);
public sealed class ReportQuery
{
    public DateOnly FromDate {get;init;}
    public DateOnly ToDate {get;init;}
    public string? Search {get;init;}
    public int PageNumber {get;init;}=1;
    public int PageSize {get;init;}=20;
    public void Check()
    {
        if (FromDate.Year<1900 || ToDate<FromDate || ToDate.DayNumber-FromDate.DayNumber>365 ||
            Search?.Length>100 || PageNumber<1 || PageSize is <1 or >100) throw new RequestFailure(400);
    }
}
public interface IReports
{
    IAsyncEnumerable<ReportRow> Export(int actor,string kind,ReportQuery query,CancellationToken ct);
    Task<Card[]> Dashboard(int actor,CancellationToken ct);
    Task<Page<ReportRow>> Report(int actor,string kind,ReportQuery query,bool export,CancellationToken ct);
}

public static class ReportCsv
{
    public static string Cell(object? value)
    {
        var text = value switch
        {
            DateTime d => d.ToString("yyyy-MM-dd",CultureInfo.InvariantCulture),
            DateOnly d => d.ToString("yyyy-MM-dd",CultureInfo.InvariantCulture),
            decimal n => n.ToString("0.00",CultureInfo.InvariantCulture),
            _ => Convert.ToString(value,CultureInfo.InvariantCulture) ?? ""
        };
        if (value is string)
        {
            // Strip invisible prefixes before checking the first spreadsheet-significant character.
            int i=0;
            while (i<text.Length && (char.IsWhiteSpace(text[i]) || char.IsControl(text[i]) ||
                char.GetUnicodeCategory(text[i])==UnicodeCategory.Format)) i++;
            bool unsafePrefix = i<text.Length && text[i] is '=' or '+' or '-' or '@' or '＝' or '＋' or '－' or '＠';
            text = new string(text.Select(c=>char.IsControl(c)?' ':c).ToArray());
            if (unsafePrefix) text = "'"+text;
        }
        return "\"" + text.Replace("\"","\"\"") + "\"";
    }

    public static string Line(string kind, ReportRow? r = null)
    {
        object?[] fields = kind switch
        {
            "headcount" => r == null ? ["Location","Department","Through","Opening","Joined","Departed","Closing"]
                : [r.Label,r.Department,r.AsOf,r.Opening,r.Joined,r.Departed,r.Closing],
            "attrition" => r == null ? ["Location","Department","Through","Opening","Departed","Closing","Attrition %"]
                : [r.Label,r.Department,r.AsOf,r.Opening,r.Departed,r.Closing,r.Attrition],
            "attendance" => r == null ? ["Employee","Location","Work date","Status","Minutes worked","Leave days"]
                : [r.Label,r.Department,r.AsOf,r.Status,r.MinutesWorked,r.LeaveDays],
            "payroll" => r == null ? ["Employee","Run","Payment date","Gross INR","TDS INR","Net INR"]
                : [r.Label,r.Department,r.AsOf,r.Gross,r.Tds,r.Net],
            _ => throw new RequestFailure(400)
        };
        return string.Join(",",fields.Select(Cell));
    }

    public static byte[] Write(string kind,IEnumerable<ReportRow> rows)
    {
        var csv = new StringBuilder("\uFEFF").AppendLine(Line(kind));
        foreach (var row in rows) csv.AppendLine(Line(kind,row));
        return Encoding.UTF8.GetBytes(csv.ToString());
    }
}
