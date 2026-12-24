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

    public static byte[] Write(string kind,IEnumerable<ReportRow> rows)
    {
        var csv = new StringBuilder("\uFEFF");
        void Row(params object?[] fields) => csv.AppendLine(string.Join(",",fields.Select(Cell)));
        switch (kind)
        {
            case "headcount":
                Row("Location","Department","Through","Opening","Joined","Departed","Closing");
                foreach(var r in rows) Row(r.Label,r.Department,r.AsOf,r.Opening,r.Joined,r.Departed,r.Closing);
                break;
            case "attrition":
                Row("Location","Department","Through","Opening","Departed","Closing","Attrition %");
                foreach(var r in rows) Row(r.Label,r.Department,r.AsOf,r.Opening,r.Departed,r.Closing,r.Attrition);
                break;
            case "attendance":
                Row("Employee","Location","Work date","Status","Minutes worked","Leave days");
                foreach(var r in rows) Row(r.Label,r.Department,r.AsOf,r.Status,r.MinutesWorked,r.LeaveDays);
                break;
            case "payroll":
                Row("Employee","Run","Payment date","Gross INR","TDS INR","Net INR");
                foreach(var r in rows) Row(r.Label,r.Department,r.AsOf,r.Gross,r.Tds,r.Net);
                break;
            default: throw new RequestFailure(400);
        }
        return Encoding.UTF8.GetBytes(csv.ToString());
    }
}
