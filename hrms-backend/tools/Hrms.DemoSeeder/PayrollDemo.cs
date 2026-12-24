using System.Data;
using System.Runtime.Versioning;
using System.Security.Cryptography;
using System.Text.Json;
using Dapper;
using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Bank;
using Hrms.Application.Features.Employees;
using Hrms.Application.Features.Statutory;
using Hrms.Infrastructure.Persistence;
using Hrms.Infrastructure.Security;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace Hrms.DemoSeeder;

internal static partial class DemoSeeder
{
    private static readonly DateOnly June = new(2026, 6, 1), November = new(2026, 11, 1);
    private static readonly PageOptions Page = new(null, 1, 100, "id", false);
    private sealed record Staff(int Number, int Id, int LocationId, int DepartmentId, int DesignationId,
        int ShiftId, int LeaveTypeId);

    [SupportedOSPlatform("windows")]
    private static async Task SeedPayroll(bool preview, CancellationToken ct)
    {
        await using var db = new SqlConnection(Connection);
        await db.OpenAsync(ct);
        foreach (var file in new[] { "Seed-Payroll.sql", "Seed-Exits.sql" })
        {
            var procedure = await File.ReadAllTextAsync(Path.Combine(AppContext.BaseDirectory, file), ct);
            await db.ExecuteAsync(new CommandDefinition(procedure, cancellationToken: ct));
        }
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);
        CommandDefinition Step(string step, string? hash = null, int? hr = null, DateTime? month = null) =>
            new("#DemoPayroll", new { step, hash, hr, month }, tx, commandTimeout: 120,
                commandType: CommandType.StoredProcedure, cancellationToken: ct);
        stage = "checking the local demo roster and empty payroll periods";
        if (!await db.QuerySingleAsync<bool>(Step("Begin")))
        {
            await tx.RollbackAsync(ct);
            Console.WriteLine("Already seeded. Skipped all writes, credentials and sign-ins.");
            return;
        }
        var staff = (await db.QueryAsync<Staff>(new CommandDefinition("#DemoExitRoster", transaction: tx,
            commandType: CommandType.StoredProcedure, cancellationToken: ct))).ToDictionary(x => x.Number);
        if (staff.Count != 50) throw new InvalidDataException();
        var root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "HRMS", "Development");
        var path = Path.Combine(root, "demo-payroll-v1.dpapi");
        stage = "checking local credential files";
        if (File.Exists(path)) throw new IOException();
        var plain = ProtectedData.Unprotect(await File.ReadAllBytesAsync(Path.Combine(root, "demo-v1.dpapi"), ct),
            null, DataProtectionScope.CurrentUser);
        Dictionary<string, string> secrets;
        try { secrets = JsonSerializer.Deserialize<Dictionary<string, string>>(plain)!; }
        finally { CryptographicOperations.ZeroMemory(plain); }
        var config = new ConfigurationBuilder().AddUserSecrets(typeof(Passwords).Assembly).Build();
        var keys = new DataKeys(true, key => config[key]);
        var store = new SqlStore(db, tx);
        var passwords = new Passwords();

        var checkerPassword = Convert.ToHexString(RandomNumberGenerator.GetBytes(18)) + "a!9";
        await db.ExecuteAsync(Step("Checker", passwords.Hash(checkerPassword)));
        secrets.Add("payroll02", checkerPassword);
        var actors = new Dictionary<int, int>();
        foreach (var (number, alias) in Workforce.Accounts.Append(new(13, "payroll02")))
        {
            stage = $"checking {alias} sign-in and employee link";
            var login = await CheckAccount(db, tx, alias, secrets[alias], ct);
            if (login.EmployeeId != staff[number].Id) throw new InvalidDataException();
            actors.Add(number, login.UserId);

        }
        int hr = actors[6], maker = actors[7], checker = actors[13];
        if (maker == checker) throw new InvalidDataException();
        Console.WriteLine("Verified all 11 demo passwords and links, including payroll and payroll02.");
        var exits = await PrepareExits(db, tx, store, keys, staff, actors, ct);
        await Salaries(store, staff, maker, checker, ct);
        foreach (var month in new[] { June, November })
        {
            stage = $"importing scheduled attendance for {month:yyyy-MM}";
            await db.ExecuteAsync(Step("Attendance", hr: hr, month: month.ToDateTime(default)));
            stage = $"closing attendance for {month:yyyy-MM}";
            await store.AttendanceLock(hr, new(month), ct);
        }
        var locked = await Runs(store, keys, staff, maker, checker, ct);
        await Settlements(store, exits, locked, hr, maker, checker, ct);
        await VerifyOutputs(store, actors, ct);
        await db.ExecuteAsync(Step("Complete"));
        if (preview)
        {
            await TryNextSteps(store, keys, maker, checker, ct);
            await tx.RollbackAsync(ct);
            Console.WriteLine("Verified preview. Rolled back all rows, no credential file created.");
            return;
        }
        stage = "protecting the checker password";
        plain = JsonSerializer.SerializeToUtf8Bytes(new { payroll02 = checkerPassword });
        bool created = false, committing = false;
        try
        {
            var encrypted = ProtectedData.Protect(plain, null, DataProtectionScope.CurrentUser);
            await using (var file = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None, 4096, true))
            {
                created = true;
                await file.WriteAsync(encrypted, ct);
                await file.FlushAsync(ct);
            }
            stage = "committing payroll and exits (check marker before retry)";
            ct.ThrowIfCancellationRequested();
            committing = true;
            await tx.CommitAsync(CancellationToken.None);
            Console.WriteLine("Committed payroll and exits to localhost / HRMS_Dev.");
        }
        catch when (created && !committing)
        {
            File.Delete(path);
            throw;
        }
        finally { CryptographicOperations.ZeroMemory(plain); }
    }

    private static async Task<Dictionary<int, Saved>> PrepareExits(SqlConnection db, SqlTransaction tx, SqlStore store,
        IDataKeys keys, Dictionary<int, Staff> staff, Dictionary<int, int> actors, CancellationToken ct)
    {
        stage = "creating five fictional former employees and demo exit policy";
        int hr = actors[6], earned = staff[1].LeaveTypeId;
        await store.Policy(hr, new("Permanent", new(2026, 4, 1), 30, earned, 30), ct);
        for (int n = 51; n <= 55; n++)
        {
            var template = staff[8] with { Number = n, LocationId = staff[n - 50].LocationId };
            var joined = new DateOnly(2019, n - 50, 1);
            var code = $"FN{n - 50:000}";
            var employee = await new EmployeeService(store).Save(hr, null,
                new(code, "Demo", $"Leaver{(char)('A' + n - 51)}", code.ToLowerInvariant() + "@hrms.example",
                    "Permanent", template.LocationId, template.DepartmentId, template.DesignationId, staff[2].Id,
                    null, null, null, joined, joined.AddYears(-25), n % 2 == 0 ? "F" : "M"), ct);
            int id = employee.Id;
            staff.Add(n, template with { Id = id });
            await db.QuerySingleAsync<int>(new CommandDefinition("org.usp_ShiftAssignment_Create",
                new { ActorUserId = hr, EmployeeId = id, template.ShiftId, EffectiveFrom = joined.ToDateTime(default),
                    EffectiveTo = (DateTime?)null }, tx, commandType: CommandType.StoredProcedure, cancellationToken: ct));
            var suffix = $"{n:0000}";
            await new BankService(store, keys).Save(hr, id, new(null, "DEMOAC" + suffix, "Sample Bank",
                "DEMO0000001", joined, null, null), ct);
            await new StatutoryService(store, keys).Save(hr, id, new(null, "DEMOPAN" + suffix, suffix,
                "DEMOUAN" + suffix, "DEMOESI" + suffix, joined, null, null), ct);
            await store.LeaveAdjust(hr, new(id, earned, November, n - 45, "Demo earned leave credit"), ct);
        }
        stage = "submitting employee resignations";
        var today = DateOnly.FromDateTime(DateTime.UtcNow.AddMinutes(330));
        foreach (int n in new[] { 10, 11, 12 })
        {
            var request = await store.Submit(actors[n], null, new(today.AddDays(35)), ct);
            if (n == 12) await store.DecideExit(actors[n], request.Id, "Withdraw", null, new(request.RowVer), ct);
        }

        var exits = new Dictionary<int, Saved>();
        foreach (int n in new[] { 15, 16, 51, 52, 53, 54, 55 })
        {
            stage = $"accepting demo exit {n} and assigning clearance";
            var last = n < 51 ? today.AddDays(30) : November.AddDays(29);
            var requested = last.AddDays(n == 53 ? -20 : -30);
            var request = await store.Submit(hr, staff[n].Id, new(last, requested), ct);
            var x = await store.DecideExit(hr, request.Id, "Accept", null,
                new(request.RowVer, last, "Synthetic notice decision", n == 53 ? 1000 : 0,
                    [new("Reporting Manager", actors[n == 16 ? 3 : 2]), new("HR", hr), new("IT", hr),
                     new("Administration", hr), new("Finance", hr)]), ct);
            var tasks = await store.Checklist(hr, x.Id, Page, ct);
            foreach (var task in tasks.Items)
            {
                if (n == 51 && task.Name is "Reporting Manager" or "IT" || n == 52 && task.Name == "Finance") continue;
                x = await store.DecideExit(task.AssignedUserId, x.Id, "Complete", task.Id,
                    new(x.RowVer, Note: "Demo handover completed"), ct);
            }
            if (n >= 53) exits.Add(n, x);
        }
        return exits;
    }
}
