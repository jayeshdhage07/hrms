# HRMS demo data

Every demo login now needs its own authenticator entry. The password helper copies only the password. Follow the [enrollment steps](../README.md#sign-in-after-the-phase-9-upgrade) once for each account and keep recovery codes separate. Seeder credential checks verify password hashes only. They do not issue sessions or reset MFA.

For Phase 7 and 8 tests, start with [payroll and exits](#payroll-and-exits). The original workforce and login instructions follow.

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
| payroll02 | EMP013 | PayrollAdmin | Added by Phase 8.1 for independent approval |
| manager01 | EMP002 | Manager | Self and 9 direct reports |
| manager02 | EMP003 | Manager | Self and 7 direct reports |
| manager03 | EMP004 | Manager | Self and 9 direct reports |
| employee01 through employee05 | EMP008 through EMP012 respectively | Employee | Self only |

The existing SuperAdmin keeps its original credentials and grants. Each demo login has a random password hashed with the API password hasher. Windows DPAPI protects the initial passwords under `%LOCALAPPDATA%\HRMS\Development\demo-v1.dpapi`. The copy command retrieves the original value even if you change a password later. Demo email addresses use a reserved domain with no inbox. Avoid password reset emails for these accounts.

## Payroll and exits

Sign in as **payroll@hrms.example** to prepare runs and **payroll02@hrms.example** to approve them. Use separate browser profiles or sign out between users. Both accounts have the PayrollAdmin role. Anyone who prepares or recalculates a run becomes a maker and cannot approve that run.

```powershell
# Copy the checker password on the Windows profile that seeded HRMS_Dev
.\hrms-backend\database\demo\Seed-DemoData.ps1 -CopyPassword payroll02
```

The second account uses a separate DPAPI file, `%LOCALAPPDATA%\HRMS\Development\demo-payroll-v1.dpapi`. The original ten passwords remain in `demo-v1.dpapi`. Use the same copy command with `payroll`, `employee01`, `manager01` or `hradmin` as needed. Follow the [UI walkthrough](UI-TEST-CHECKLIST.md#phase-81-payroll-and-exit-demo).

| Period | Employees | Starting state |
|---|---|---|
| June 2026 | All 55 | Locked, 55 published payslips. Includes LWF |
| November 2026 | EMP001–035 and FN001–005 | Locked, 40 published payslips. EMP008 has a confirmed unpaid day and EMP009 has June arrears |
| November 2026 | EMP036–040 | Approved |
| November 2026 | EMP041–045 | Calculated |
| November 2026 | EMP046–050 | Draft. EMP050 has a revised declaration awaiting review |

Only June and November have demo payroll. Both attendance months are permanently claimed. December stays open for the Phase 6 examples. The current-month payroll dashboard can show zero. Filter the reports to the historical periods above. Five additional fictional leavers preserve the original employees' December attendance. The November workforce goes from 55 to 50. Two of the 50 have future last days set 30 days after import.

The six monthly salary examples span ₹15,000 to ₹1,50,000. A synthetic permanent employee policy uses 30 days' notice, DEMO-EL and a 30-day encashment divisor. The historical settlements use ₹30,000 leave wages and ₹21,000 gratuity wages, with regular salary treated as paid. These are trial inputs. The existing development payroll and gratuity rules remain provisional. No actual payments or statutory filings are made.

### Reproduce on an unseeded development database

Apply migrations through 044, import the original workforce and [time examples](ATTENDANCE-LEAVE.md), then run the following under the original Windows user with the API development encryption key. The historical fixtures require the 2026 leave policies and completed June and November periods. Use a separate [test database](../README.md#build-and-test) for automated tests.

```powershell
.\hrms-backend\database\demo\Seed-Payroll.ps1 -Preview
.\hrms-backend\database\demo\Seed-Payroll.ps1
```

Preview exercises the workflows and rolls back, including the checker account. SQL identities can advance. The import requires the original roster and demo passwords, unoccupied payroll and exit records, and open periods. A conflict stops the import. The `HRMS.Demo.PayrollExit.v1` audit marker skips subsequent imports, including previews, so UI edits persist. Use the read-only verification command below for current totals and run IDs.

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
