using System.Data;
using Dapper;
using Hrms.Application.Features;
using Hrms.Application.Features.Bank;
using Hrms.Application.Features.Documents;
using Hrms.Application.Features.Employees;
using Hrms.Application.Features.Organisation;
using Hrms.Application.Features.Statutory;
using Hrms.Domain;
using Hrms.Infrastructure.Persistence;
using Microsoft.Data.SqlClient;

namespace Hrms.DemoSeeder;

internal sealed class Workforce(SqlConnection db, SqlTransaction tx, SqlStore store, int actor, IDataKeys keys,
    DemoDocuments files)
{
    public static readonly Dictionary<int, string> Accounts = new()
    {
        [6] = "hradmin", [7] = "payroll", [2] = "manager01", [3] = "manager02", [4] = "manager03",
        [8] = "employee01", [9] = "employee02", [10] = "employee03", [11] = "employee04", [12] = "employee05"
    };

    private static readonly string[] Cities = ["Pune", "Mumbai", "Nagpur", "Nashik", "Chhatrapati Sambhajinagar"];
    private static readonly string[] Departments = ["HR", "Information Technology", "Finance", "Accounts", "Sales",
        "Marketing", "Operations", "Administration", "Quality Assurance", "Customer Support"];
    private static readonly string[] Titles = ["Managing Director", "HR Manager", "IT Manager", "Finance Manager",
        "Operations Manager", "HR Executive", "Payroll Analyst", "Recruiting Coordinator", "Software Engineer",
        "Financial Analyst", "Accountant", "Sales Executive", "Technical Lead", "Marketing Executive",
        "Operations Associate", "Office Administrator", "QA Engineer", "Support Specialist", "Senior Engineer", "Trainee"];
    private static readonly string[] First = [
        "Aditi", "Nikhil", "Smita", "Rohan", "Anagha", "Sagar", "Mitali", "Ajay", "Meera", "Omkar",
        "Sneha", "Vivek", "Riya", "Ravi", "Swara", "Akash", "Kavya", "Manish", "Neha", "Amit",
        "Avantika", "Rohit", "Saee", "Amol", "Nisha", "Nitin", "Trupti", "Aditya", "Anjali", "Vinay",
        "Priya", "Sahil", "Sakshi", "Kunal", "Tanvi", "Aniket", "Gauri", "Yash", "Deepa", "Prasad",
        "Isha", "Swapnil", "Shruti", "Arjun", "Vaidehi", "Jay", "Anuja", "Abhay", "Maya", "Pranav"];
    private static readonly string[] Last = ["Patil", "Shinde", "Joshi", "Pawar", "Deshmukh", "Kulkarni", "Naik",
        "Kadam", "More", "Jadhav", "Bhosale", "Deshpande", "Gokhale", "Salunkhe", "Sawant", "Mane", "Raut"];

    // Department index, designation index, manager's demo number, grade index.
    private static (int Dept, int Title, int Manager, int Grade) Assignment(int n) => n switch
    {
        1 => (7, 0, 0, 4), 2 => (0, 1, 1, 3), 3 => (1, 2, 1, 3), 4 => (2, 3, 1, 3), 5 => (6, 4, 1, 3),
        6 => (0, 5, 2, 1), 7 => (2, 6, 4, 2), 13 => (1, 12, 3, 2),
        48 or 49 or 50 => (6, 19, 5, 0),
        _ => ((n - 8) % 10) switch
        {
            0 => (0, 7, 2, 1), 1 => (1, 8, n == 9 ? 3 : 13, 1), 2 => (2, 9, 4, 2),
            3 => (3, 10, 4, 1), 4 => (4, 11, 5, 1), 5 => (5, 13, 5, 1), 6 => (6, 14, 5, 1),
            7 => (7, 15, 2, 1), 8 => (8, 16, 3, 1), _ => n == 17 ? (1, 18, 3, 2) : (9, 17, 5, 1)
        }
    };

    private Task<int> Create(string procedure, object args, CancellationToken ct) =>
        db.QuerySingleAsync<int>(new CommandDefinition(procedure, args, tx,
            commandType: CommandType.StoredProcedure, cancellationToken: ct));

    private async Task<int[]> Masters(Master kind, string prefix, string[] names, CancellationToken ct)
    {
        var service = new MasterService(store);
        var ids = new List<int>();
        foreach (var name in names)
        {
            bool location = kind == Master.Location;
            var edit = new MasterEdit($"{prefix}{ids.Count + 1:000}", location ? name + " Office" : name,
                location ? name : null, location ? "MH" : null, true, null);
            ids.Add((await service.Save(actor, kind, null, edit, ct)).Id);
        }
        return ids.ToArray();
    }

    public async Task<Dictionary<int, int>> Import(CancellationToken ct)
    {
        await Create("org.usp_Company_Create", new { ActorUserId = actor, LegalName = "Sahyadri Technologies Pvt. Ltd.",
            RegisteredAddress = "Demo Campus, Pune, Maharashtra" }, ct);
        var locations = await Masters(Master.Location, "LOC", Cities, ct);
        var departments = await Masters(Master.Department, "DEP", Departments, ct);
        var titles = await Masters(Master.Designation, "DES", Titles, ct);
        var grades = new List<int>();
        foreach (string name in new[] { "Entry", "Associate", "Senior", "Manager", "Director" })
            grades.Add(await Create("org.usp_Grade_Create", new { ActorUserId = actor, Code = $"G{grades.Count + 1}", name }, ct));
        var shifts = new List<int>();
        foreach (var (name, start, end) in new[] { ("General", 9, 18), ("Morning", 6, 14), ("Evening", 14, 22) })
            shifts.Add(await Create("org.usp_Shift_Create", new { ActorUserId = actor, Code = $"SH{shifts.Count + 1}",
                name, StartTime = TimeSpan.FromHours(start), EndTime = TimeSpan.FromHours(end),
                EndsNextDay = false, WeeklyOffMask = (byte?)null }, ct));

        var employees = new EmployeeService(store);
        var bank = new BankService(store, keys);
        var statutory = new StatutoryService(store, keys);
        var documents = new DocumentService(store, files, files, keys);
        var ids = new Dictionary<int, int>();
        for (int n = 1; n <= 50; n++)
        {
            var (dept, title, manager, grade) = Assignment(n);
            int city = (n - 1) % Cities.Length;
            bool transfer = n is >= 11 and <= 40;
            var joined = new DateOnly(2020, 1, 6).AddMonths(n);
            var code = $"EMP{n:000}";
            var type = n >= 48 ? "Intern" : n % 7 == 0 ? "Contract" : n % 11 == 0 ? "FixedTerm" : "Permanent";
            var edit = new EmployeeEdit(code, First[n - 1], Last[(n - 1) % Last.Length],
                Accounts.GetValueOrDefault(n, code.ToLowerInvariant()) + "@hrms.example", type,
                locations[transfer ? (city + 1) % Cities.Length : city], departments[dept], titles[title],
                manager == 0 ? null : ids[manager], grades[grade], null, null, joined,
                joined.AddYears(-22 - (grade * 4 + n % 4)).AddDays(-n), n % 2 == 1 ? "F" : "M");
            var saved = await employees.Save(actor, null, edit, ct);
            int id = ids[n] = saved.Id;
            if (transfer)
                await employees.Save(actor, id, edit with { LocationId = locations[city], EffectiveFrom = joined.AddMonths(6),
                    RowVer = saved.RowVer, DateOfJoining = null, DateOfBirth = null, Gender = null }, ct);
            await Create("org.usp_ShiftAssignment_Create", new { ActorUserId = actor, EmployeeId = id,
                ShiftId = shifts[(n - 1) % 3], EffectiveFrom = joined.ToDateTime(default), EffectiveTo = (DateTime?)null }, ct);
            var suffix = $"{n:0000}";
            await bank.Save(actor, id, new(null, "DEMOAC" + suffix, "Sample Bank", $"DEMO000000{city + 1}", joined, null, null), ct);
            await statutory.Save(actor, id, new(null, "DEMOPAN" + suffix, suffix, "DEMOUAN" + suffix,
                "DEMOESI" + suffix, joined, null, null), ct);
            var b = await bank.Get(actor, id, joined, ct);
            var s = await statutory.Get(actor, id, joined, ct);
            if (new[] { b.Account, s.Pan, s.Uan, s.Esi }.Any(x => x != "••••" + suffix) || s.AadhaarLast4 != suffix)
                throw new InvalidDataException();
            await DemoDocuments.Upload(documents, actor, id, n, false, ct);
            if (n <= 25) await DemoDocuments.Upload(documents, actor, id, n, true, ct);
        }
        return ids;
    }

    public static IEnumerable<int> VisibleTo(int number) => Enumerable.Range(1, 50)
        .Where(i => number is 6 or 7 || i == number || Assignment(i).Manager == number);
}
