# Phase 5.1 demo data

Phase 6 adds [attendance and leave examples](ATTENDANCE-LEAVE.md) to this starting workforce. The original counts and unconfigured weekly offs below describe the state before the optional time demo.

## Sign in

Use [the local sign-in page](https://localhost:4200/auth/login) with **hradmin@hrms.example** to edit organisation and employee data. Sign out of any existing session first. If needed, [start the API and Angular](../README.md).

From the repository root in PowerShell, copy the initial password for one account.

```powershell
.\hrms-backend\database\demo\Seed-DemoData.ps1 -CopyPassword hradmin
```

Paste into the password box, sign in, then clear the clipboard with `Set-Clipboard -Value ''`. If Windows clipboard history is enabled, remove the entry there too. Use the Windows profile that ran the import. Replace `hradmin` with another alias from this table and append `@hrms.example` to the alias when signing in.

| Alias | Linked employee | Role | Initial directory |
|---|---|---|---|
| hradmin | EMP006 | HRAdmin | All 50, including protected details and documents |
| payroll | EMP007 | PayrollAdmin | All 50, protected details read-only |
| manager01 | EMP002 | Manager | Self and 9 direct reports |
| manager02 | EMP003 | Manager | Self and 7 direct reports |
| manager03 | EMP004 | Manager | Self and 9 direct reports |
| employee01 through employee05 | EMP008 through EMP012 respectively | Employee | Self only |

The existing SuperAdmin keeps its original credentials and grants. Each demo login has a random password hashed with the API password hasher. Windows DPAPI protects the initial passwords under `%LOCALAPPDATA%\HRMS\Development\demo-v1.dpapi`. The copy command retrieves the original value even if you change a password later. Demo email addresses use a reserved domain with no inbox. Avoid password reset emails for these accounts.

## What to test

Follow the [UI checklist](UI-TEST-CHECKLIST.md). The starting company is the fictional Sahyadri Technologies Pvt. Ltd. All names and identifiers are examples. Never use them for payments, filings or correspondence.

| Data | Starting values |
|---|---|
| Locations | 10 employees each in Pune, Mumbai, Nagpur, Nashik and Chhatrapati Sambhajinagar |
| Organisation | 10 departments, 20 designations, 5 grades |
| Sample shifts | General 09:00–18:00, Morning 06:00–14:00, Evening 14:00–22:00, 50 assignments. Weekly offs unspecified |
| Workforce | EMP001–EMP050 with reporting lines, 50 initial assignments and 30 transfers |
| Protected details | 50 bank and 50 statutory records. Encrypted account, PAN, UAN and ESI values. Only the last four Aadhaar digits are stored |
| Files | 50 released welcome letters and 25 HR-only onboarding notes. Each PDF is encrypted and stored under the API development document directory |

Company, grade, shift and assignment records provide database context. Phase 5 has organisation screens for locations, departments and designations. The shift times are examples awaiting business decisions. The import leaves statutory rates, payroll, attendance, leave, holidays and exits alone.

## Import and verification

The [runner](../hrms-backend/database/demo/Seed-DemoData.ps1) is separate from numbered migrations. It requires local Windows authentication, SQL Server shared memory, `HRMS_Dev` through migration 017, the API development key in user-secrets, .NET 10, sqlcmd, Windows Defender and Windows OCR. Run under the same Windows profile as the development API.

```powershell
# First import or safe repeat
.\hrms-backend\database\demo\Seed-DemoData.ps1

# Read counts without running the seeder
sqlcmd -S localhost -E -d HRMS_Dev -b -W -f 65001 -i .\hrms-backend\database\demo\Verify-DemoData.sql
```

A first import refuses existing workforce or organisation data, reserved email conflicts or an existing credential file. A session lock serialises imports. The connection-local provisioning procedure creates the ten role links using existing roles. The signed-in HR demo account creates the workforce through the application services and stored procedures. The tool checks every PDF before opening the write transaction, then verifies downloads, masking and directory scopes before commit.

A committed `DemoSeedCompleted` audit entry for `HRMS.Demo.Workforce.v1` makes subsequent runs read-only for demo data. Edits and retirements persist. Counts may therefore differ later. There is no automatic reset. Keep the database, the original API key and the private document store together when backing up the environment. If the process is interrupted during commit, check the read-only report before retrying and preserve the files until the database state is known.
