using System.Data;
using System.Runtime.Versioning;
using System.Security.Cryptography;
using System.Text.Json;
using Dapper;
using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Documents;
using Hrms.Application.Features.Employees;
using Hrms.Infrastructure.Persistence;
using Hrms.Infrastructure.Security;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;

namespace Hrms.DemoSeeder;

internal static partial class DemoSeeder
{
    private const string Connection = "Server=lpc:localhost;Database=HRMS_Dev;Integrated Security=True;" +
        "Encrypt=Optional;Pooling=False;Application Name=HRMS local demo";
    private static string stage = "connecting to local SQL Server";

    public static async Task<int> Main(string[] args)
    {
        if (!OperatingSystem.IsWindows() || args is not ["seed" or "payroll" or "payroll-preview"]) return 2;
        using var stop = new CancellationTokenSource();
        Console.CancelKeyPress += (_, e) => { e.Cancel = true; stop.Cancel(); };
        try
        {
            if (args[0] == "seed") await Run(stop.Token);
            else await SeedPayroll(args[0] == "payroll-preview", stop.Token);
            return 0;
        }
        catch (Exception ex)
        {
            // SQL exception messages may contain field values. Report only safe diagnostic metadata.
            var reason = ex switch
            {
                SqlException { Number: 51004 } => "Existing business data or reserved email conflict",
                SqlException sql => $"SQL {sql.Number} in {sql.Procedure} line {sql.LineNumber}",
                RequestFailure failure => $"Application status {failure.Status}",
                Hrms.Application.Features.Payroll.PayrollIssue issue => issue.Message,
                _ => ex.GetType().Name
            };
            Console.Error.WriteLine($"Stopped while {stage}. {reason}.");
            return 1;
        }
    }

    [SupportedOSPlatform("windows")]
    private static async Task Run(CancellationToken ct)
    {
        await using var db = new SqlConnection(Connection);
        await db.OpenAsync(ct);
        var sql = await File.ReadAllTextAsync(Path.Combine(AppContext.BaseDirectory, "Provision.sql"), ct);
        await db.ExecuteAsync(new CommandDefinition(sql, cancellationToken: ct));
        if (!await db.QuerySingleAsync<bool>(new CommandDefinition("#DemoProvision", new { Step = "Begin" },
                commandType: CommandType.StoredProcedure, cancellationToken: ct)))
        {
            Console.WriteLine("Already seeded. Skipped all writes, including credentials and files.");
            return;
        }

        var root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "HRMS", "Development");
        var path = Path.Combine(root, "demo-v1.dpapi");
        stage = "checking for a pre-existing credential file";
        if (File.Exists(path)) throw new IOException();
        stage = "validating the API development encryption key";
        var config = new ConfigurationBuilder().AddUserSecrets(typeof(Passwords).Assembly).Build();
        var keys = new DataKeys(true, key => config[key]);
        using (await keys.Resolve(null, ct)) { }
        stage = "inspecting synthetic PDFs with Defender and Windows OCR";
        Console.WriteLine("Checking 75 synthetic PDFs before opening the import transaction.");
        var files = new DemoDocuments(root);
        await files.Prepare(ct);

        stage = "provisioning the demo HR account";
        var passwords = new Passwords();
        var secrets = Workforce.Accounts.Values.ToDictionary(a => a,
            _ => Convert.ToHexString(RandomNumberGenerator.GetBytes(18)) + "a!9");
        var hashes = secrets.ToDictionary(pair => pair.Key, pair => passwords.Hash(pair.Value));
        bool committing = false, created = false;
        try
        {
            await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);
            var store = new SqlStore(db, tx);

            Task Provision(string step, string? alias = null, int? employeeId = null) =>
                db.ExecuteAsync(new CommandDefinition("#DemoProvision", new { Step = step, Alias = alias,
                    Hash = alias == null ? null : hashes[alias], EmployeeId = employeeId }, tx,
                    commandType: CommandType.StoredProcedure, cancellationToken: ct));
            Task<DemoAccount> Login(string alias) => CheckAccount(db, tx, alias, secrets[alias], ct);

            await Provision("Create", "hradmin");
            var hr = await Login("hradmin");
            stage = "creating organisation and employee records and verifying encrypted data";
            var workforce = new Workforce(db, tx, store, hr.UserId, keys, files);
            var ids = await workforce.Import(ct);

            Console.WriteLine("Verified 50 masked bank and statutory records and 75 PDF downloads.");

            stage = "linking accounts and checking sign-in and employee scope";
            foreach (var (number, alias) in Workforce.Accounts)
            {
                await Provision(alias == "hradmin" ? "Link" : "Create", alias, ids[number]);
                var profile = await Login(alias);
                var page = await new EmployeeService(store).List(profile.UserId, new Listing { PageSize = 100 }, ct);
                var expected = Workforce.VisibleTo(number).Select(i => ids[i]).ToHashSet();
                if (profile.EmployeeId != ids[number] || page.Total != expected.Count ||
                    !expected.SetEquals(page.Items.Select(e => e.EmployeeId))) throw new InvalidDataException();
                if (number == 8)
                {
                    var docs = await new DocumentService(store, files, files, keys).List(profile.UserId, ids[number], new(), ct);
                    if (docs.Total != 1 || !docs.Items.Single().ReleasedToEmployee) throw new InvalidDataException();
                }

                Console.WriteLine($"Verified {alias} password and directory scope ({page.Total}).");
            }
            await Provision("Complete");
            stage = "protecting generated passwords for this Windows profile";
            var plain = JsonSerializer.SerializeToUtf8Bytes(secrets);
            try
            {
                var encrypted = ProtectedData.Protect(plain, null, DataProtectionScope.CurrentUser);
                await using var file = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None, 4096, true);
                created = true;
                await file.WriteAsync(encrypted, ct);
                await file.FlushAsync(ct);
            }
            finally { CryptographicOperations.ZeroMemory(plain); }
            stage = "committing the import (check the completion marker before retrying)";
            ct.ThrowIfCancellationRequested();
            committing = true;
            await tx.CommitAsync(CancellationToken.None);
            Console.WriteLine("Committed demo records to localhost / HRMS_Dev.");
        }
        catch when (!committing)
        {
            // Never discard files if a commit might have reached SQL Server.
            if (created) File.Delete(path);
            await files.Cleanup();
            throw;
        }
    }

    // Offline verification of synthetic credentials. Never issue a password-only API session.
    private sealed class DemoAccount
    {
        public int UserId { get; set; }
        public int? EmployeeId { get; set; }
        public string PasswordHash { get; set; } = "";
        public bool IsActive { get; set; }
        public DateTime? LockoutEndUtc { get; set; }
    }

    private static async Task<DemoAccount> CheckAccount(SqlConnection db, SqlTransaction tx,
        string alias, string password, CancellationToken ct)
    {
        var account = await db.QuerySingleAsync<DemoAccount>(new CommandDefinition("auth.usp_User_GetForLogin",
            new { Email = alias + "@hrms.example" }, tx, commandType: CommandType.StoredProcedure, cancellationToken: ct));
        if (!account.IsActive || account.LockoutEndUtc > DateTime.UtcNow ||
            !new Passwords().Verify(account.PasswordHash, password)) throw new InvalidDataException();
        return account;
    }
}
