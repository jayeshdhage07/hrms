using System.Globalization;
using Microsoft.VisualBasic.FileIO;

namespace Hrms.Application.Features.Time;

public sealed record ImportEdit(string Csv, string EmployeeColumn, string TimeColumn, string DirectionColumn,
    string DeviceColumn, bool Commit);
public sealed record DevicePunch(int LineNumber, string EmployeeCode, DateTime AtUtc, string Direction, string DeviceId);
public sealed record ImportLine(int LineNumber, string Outcome);
public sealed record ImportResult(bool Committed, ImportLine[] Lines);

public static class BiometricCsv
{
    public static (List<DevicePunch> Rows, List<ImportLine> Errors) Parse(ImportEdit edit)
    {
        if (string.IsNullOrWhiteSpace(edit.Csv) || edit.Csv.Length > 200000) throw new RequestFailure(400);
        using var source = new StringReader(edit.Csv.TrimStart('\uFEFF'));
        using var parser = new TextFieldParser(source) { HasFieldsEnclosedInQuotes = true, TrimWhiteSpace = true };
        parser.SetDelimiters(",");
        var lines = new List<DevicePunch>();
        var errors = new List<ImportLine>();
        try
        {
            var header = parser.ReadFields() ?? throw new RequestFailure(400);
            string[] names = [edit.EmployeeColumn,edit.TimeColumn,edit.DirectionColumn,edit.DeviceColumn];
            var map = names.Select(n => Array.FindIndex(header,x => string.Equals(x,n,StringComparison.OrdinalIgnoreCase))).ToArray();
            if (names.Any(string.IsNullOrWhiteSpace) || map.Contains(-1) || map.Distinct().Count() != 4 ||
                header.Distinct(StringComparer.OrdinalIgnoreCase).Count() != header.Length)
                return (lines, [new(1,"Check column names and mapping")]);
            while (!parser.EndOfData)
            {
                if (lines.Count + errors.Count >= 100) return ([], [new(1,"Split into files of up to 100 rows")]);
                int number = (int)parser.LineNumber;
                var row = parser.ReadFields();
                if (row == null || row.Length != header.Length) { errors.Add(new(number,"Column count mismatch")); continue; }
                string employee = row[map[0]], direction = row[map[2]].ToUpperInvariant(), device = row[map[3]];
                if (employee.Length is 0 or > 20 || device.Length is 0 or > 60 || direction is not ("IN" or "OUT") ||
                    employee.Any(char.IsControl) || device.Any(char.IsControl))
                    errors.Add(new(number,"Check employee code, IN/OUT and device ID"));
                else if (!DateTime.TryParseExact(row[map[1]], ["yyyy-MM-dd HH:mm:ss","yyyy-MM-dd HH:mm","yyyy-MM-ddTHH:mm:ss"],
                    CultureInfo.InvariantCulture,DateTimeStyles.None,out var time) || time.Year is < 1900 or > 9900)
                    errors.Add(new(number,"Expected local yyyy-MM-dd HH:mm:ss"));
                else lines.Add(new(number,employee,TimeRules.Utc(time),direction,device));
            }
        }
        catch (MalformedLineException) { errors.Add(new((int)parser.ErrorLineNumber,"Malformed CSV")); }
        if (lines.Count + errors.Count == 0) errors.Add(new(1,"No data rows"));
        return (lines,errors);
    }
}
