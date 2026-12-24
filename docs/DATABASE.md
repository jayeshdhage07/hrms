# Database guidelines (SQL Server locally, Azure SQL in cloud)

## 1. Create the database

### Local SQL Server

Use SQL Server 2025 Developer or Express for ongoing development. SSMS is a client.
Connect to the local instance with Windows authentication. For first-time setup, run
these batches from master with database creation rights. Enabling snapshot reads
requires exclusive access to the database. Close other connections first.

```sql
IF DB_ID(N'HRMS_Dev') IS NULL
    CREATE DATABASE HRMS_Dev;
GO
IF EXISTS (SELECT 1 FROM sys.databases WHERE name = N'HRMS_Dev' AND is_read_committed_snapshot_on = 0)
    ALTER DATABASE HRMS_Dev SET READ_COMMITTED_SNAPSHOT ON;
GO
```

From the repository root in PowerShell, use the [migration runner](../hrms-backend/database/Run-Database.ps1).
The runner needs schema deployment permissions and uses the current Windows identity.
The exact server name `localhost` selects SQL Server shared memory on the same computer.
Other names use encrypted connections with certificate validation.

```powershell
$target = @{ Server = 'localhost'; Database = 'HRMS_Dev' }
.\hrms-backend\database\Run-Database.ps1 @target -DryRun
.\hrms-backend\database\Run-Database.ps1 @target
.\hrms-backend\database\Run-Database.ps1 @target -VerifyReplay
.\hrms-backend\database\Run-Database.ps1 @target
sqlcmd -S localhost -E -d HRMS_Dev -b -W -f 65001 -i .\hrms-backend\database\tests\database_verification.sql
```

Use the complete sequence. Running only `002` on an upgraded database would restore
the older employee and authentication procedures. The local verification script
requires SQL compatibility level 160 or later for its synthetic paging fixture.
Use a development database. Tests roll back their rows but may consume identity
and rowversion values. Check the sqlcmd exit code before accepting the results.

### Switch an existing SQL Server 2025 Evaluation instance to Enterprise Developer

This optional maintenance procedure is for the local, stand-alone default instance `MSSQLSERVER`
on `localhost`. Microsoft lists [Evaluation Enterprise to Enterprise Developer](https://learn.microsoft.com/en-us/sql/database-engine/install-windows/supported-version-and-edition-upgrades-2025?view=sql-server-ver17#sql-server-2025-edition-upgrade)
as a supported in-place upgrade. Developer is for development and testing only. Follow the
[Microsoft Setup guide](https://learn.microsoft.com/en-us/sql/database-engine/install-windows/upgrade-to-a-different-edition-of-sql-server-setup?view=sql-server-ver17).
The SQL service will restart. Schedule downtime and keep the existing instance and database names.

1. In SSMS connect to `localhost` with Windows Authentication. Run both read-only checks below and save the results and Git commit ID.
   Confirm the instance is stand-alone and the version starts with 17. Stop the HRMS API, tests, and other writers.
2. In SSMS right-click each of `HRMS_Dev` and `HRMS_Test`, select **Tasks → Back Up**, choose **Full**,
   **Copy-only**, and a new, protected disk file for each database. Under **Media Options**, enable
   **Verify backup when finished** and **Perform checksum before writing to media**. Check the destinations
   and confirm both backups completed. Back up the system databases and confirm recovery of the user backups
   on a separate test instance before proceeding. Preserve matching encrypted documents, PII key versions,
   and the local Data Protection keys in protected storage outside Git. Stop if recovery cannot be verified.
3. Close SSMS connections. Get **SQL Server 2025 Enterprise Developer** from the
   [Microsoft downloads page](https://www.microsoft.com/en-us/sql-server/sql-server-downloads).
   Use the Developer media. Run its `setup.exe` as administrator and choose **Maintenance → Edition Upgrade**.
4. On **Product Key**, select the free **Enterprise Developer** edition. Review the license terms and accept
   them if appropriate. On **Select Instance**, choose **MSSQLSERVER**. Cancel if the exact target edition
   or instance is unavailable. A new named instance would leave the existing localhost server on Evaluation.
5. Resolve any failed rules. Review **Ready to Upgrade Edition** and select **Upgrade** only when the
   instance and target match. Save the summary log and restart the machine if Setup requests it.
6. Reconnect in SSMS. Repeat both checks from the same trusted Git revision. Expect Developer in the edition, both databases ONLINE,
   unchanged compatibility and snapshot settings, and matching migration counts and highest versions.
   At Phase 9E both databases have 44 journal entries through 044. Existing HRMS connection strings stay unchanged.
7. Follow [Build and test](../README.md#build-and-test) for the existing migrated test database, then
   verify health, MFA sign-in and access to an existing protected document. If anything differs, keep writers
   stopped and inspect Setup logs and SQL service status before considering recovery. Do not overwrite either database.

From the repository root, run this PowerShell comparison before and after Setup. It reads the existing
journal and checks every consecutive version, exact filename and normalized SHA-256 hash. A missing,
extra or altered entry stops verification. Investigate any mismatch before continuing. Do not apply
migrations to conceal a difference. This checks recorded history, not manual schema edits.

```powershell
git rev-parse HEAD
foreach ($database in 'HRMS_Dev', 'HRMS_Test') {
    .\hrms-backend\database\Run-Database.ps1 -Server localhost -Database $database -CheckJournal
}
```

In SSMS on the same instance, check database status and edition.

```sql
SELECT SERVERPROPERTY('ServerName') AS ServerName,
       SERVERPROPERTY('Edition') AS Edition,
       SERVERPROPERTY('ProductVersion') AS ProductVersion,
       SERVERPROPERTY('IsClustered') AS IsClustered;
SELECT name, state_desc, compatibility_level, is_read_committed_snapshot_on
FROM sys.databases
WHERE name IN (N'HRMS_Dev', N'HRMS_Test');
SELECT N'HRMS_Dev' AS DatabaseName, COUNT(*) AS JournalRows, MAX(VersionNumber) AS LatestVersion
FROM HRMS_Dev.dbo.SchemaVersion
UNION ALL
SELECT N'HRMS_Test', COUNT(*), MAX(VersionNumber) FROM HRMS_Test.dbo.SchemaVersion;
```

### Azure SQL (Azure CLI)
Replace values in `< >`. Creating resources costs money; check the pricing page first.
```powershell
az login
az group create -n rg-hrms-dev -l centralindia
az sql server create -g rg-hrms-dev -n <unique-server-name> -l centralindia `
  --enable-ad-only-auth --external-admin-principal-type User `
  --external-admin-name <you@domain> --external-admin-sid <your-entra-object-id>
az sql db create -g rg-hrms-dev -s <unique-server-name> -n hrms -e GeneralPurpose -f Gen5 -c 1 `
  --compute-model Serverless --auto-pause-delay 60 --backup-storage-redundancy Local
az sql server firewall-rule create -g rg-hrms-dev -s <unique-server-name> -n dev-pc `
  --start-ip-address <your-public-ip> --end-ip-address <your-public-ip>
```
Connect from SSMS with Microsoft Entra authentication. Serverless auto-pause causes a slow first
request; turn it off for production if that matters. Choose backup redundancy for production deliberately.

### Least-privilege access for the API (run in the hrms database)

Migration 010 creates `app_executor`. Migration 042 revokes schema-wide execution and grants individual procedures. Every subsequent migration must grant only the entry points the application calls. Keep bootstrap, internal helpers and direct table access outside this role.
After deployment, provision only the intended managed identity and assign the role.
Do not run the Windows-authenticated local command against Azure as a deployment plan.

```sql
CREATE USER [<app-service-name>] FROM EXTERNAL PROVIDER;   -- its managed identity
ALTER ROLE app_executor ADD MEMBER [<app-service-name>];
```
No table permissions and never `db_owner` for the application.

Connection string (no password):
`Server=tcp:<server>.database.windows.net,1433;Database=hrms;Authentication=Active Directory Default;Encrypt=True;`

### Azure SQL differences
No `USE <db>`, no SQL Server Agent (use Azure Functions timer or Elastic Jobs), no cross-database queries.

## 2. Conventions
| Item | Rule |
|---|---|
| Schemas | org, hr, att, lv, pay, auth, audit |
| Tables | Singular PascalCase (`hr.Employee`) |
| Keys | `<Table>Id INT/BIGINT IDENTITY`; `PK_`, `FK_`, `UQ_`, `CK_`, `DF_`, `IX_` names |
| Procedures | `schema.usp_Entity_Action`; never the `sp_` prefix |
| Text | `NVARCHAR` with sized lengths (Marathi names must work) |
| Money / time | `DECIMAL(18,2)` / `DATETIME2(3)` UTC; business dates `DATE` |
| Every business table | CreatedAtUtc, CreatedBy, ModifiedAtUtc, ModifiedBy, RowVer; soft delete where history matters |
| Indexes | Every FK used in joins; filtered and covering indexes from real query plans |

## 3. Procedure rules
- `CREATE OR ALTER`, `SET NOCOUNT ON`, `SET XACT_ABORT ON`, transaction for multi-statement writes,
  `TRY...CATCH` with `THROW`.
- Error numbers: 50401 unauthenticated, 50403 forbidden, 50404 not found, 50409 conflict. The API
  maps them to HTTP codes; 2601/2627 map to 409.
- No `SELECT *`. Dynamic SQL only via `sp_executesql` with parameters (note: it needs table permissions,
  so avoid it).
- Lists: `OFFSET/FETCH` with a capped page size and total count.
- Updates take `@RowVer` and fail with 50409 if the row changed.
- Permission and data scope are checked inside the procedure from `@ActorUserId`.

## 4. Scripts
- Numbered, idempotent, forward-only. Never edit a script already applied in a shared environment.
- No passwords, real employee data or environment names in scripts.
- Put consecutive `NNN_name.sql` files in the database root. Use UTF-8 and standalone
  `GO` lines between batches. Reserve those lines for batch boundaries. No SQLCMD
  includes, repetition counts, database switches or top-level transaction control.
- The runner holds a transaction-owned SQL application lock and applies all pending
  batches with the journal in one transaction. `dbo.SchemaVersion` records version,
  filename, SHA-256 of UTF-8 text normalised to LF without BOM, and UTC application time.
  Missing, renumbered, renamed or modified applied scripts stop deployment.
- Normal runs skip recorded versions. `-DryRun` executes pending scripts and rolls back.
  `-VerifyReplay` requires the full set applied, executes all files again, compares
  exact seed counts, table inventory and partition row counts, and final SQL module
  definitions, then rolls back. These checks do not compare every individual row.
- Journal checks protect the applied files. They do not detect arbitrary manual changes
  to a live schema. Use a new forward migration for corrections.

## 5. Table catalogue
| Schema | Tables |
|---|---|
| org | Company, Location, Department, Designation, Grade, Shift, ShiftAssignment, HolidayCalendar, Holiday |
| hr | Employee, EmployeeStatutory, EmployeeBank, EmployeeDocument, EmploymentHistory, ExitRequest, ClearanceItem |
| att | AttendancePunch, AttendanceDay, RegularizationRequest, PeriodLock |
| lv | LeaveType, LeavePolicy, LeaveLedger, LeaveRequest, LeaveDay |
| pay | SalaryComponent, SalaryStructure, EmployeeSalary, TaxDeclaration, StatutoryRate, PayrollRun, PayrollRunEmployee, PayrollLine, Payslip |
| auth | AppUser, Role, Permission, UserRole, RolePermission, RolePermissionScope, RefreshToken, PasswordResetToken |
| audit | AuditLog |
| dbo | SchemaVersion |

The Phase 7 payroll schema starts at 028. Approved calculation rows are immutable. Corrections to locked results go in a later run.

## 6. Phase 3 procedure contracts

| Scripts | Responsibility |
|---|---|
| 001–003 | Original foundation, reference procedures, roles, permissions and provisional rates |
| 004–006 | Missing audit columns, validation, indexes, master tables, dated assignments, employee details and exit records |
| 007 | Role-permission scopes and access checks from the [plan](PLAN.md) |
| 008 | Organisation Get, Search, Create and Update procedures, including single-company configuration and shift/holiday administration |
| 009 | Employee search, detail, changes, history, identity, date-effective bank/statutory records, document metadata, exits and assigned clearance |
| 010 | Active account checks, scoped access output, login and token audit, refresh family revocation and the execute-only application role |

- The API supplies `@ActorUserId` from the access token. Resolve rows per permission through
  `auth.ufn_Grants` and `hr.ufn_EmployeeScope`. An unlinked account cannot use Own or Team.
  Team covers direct reports. Manager self-service requires an additional Own grant.
  `auth.usp_User_GetAccess` returns roles followed by permission/scope pairs. Distinct
  scopes for one permission must be preserved by clients.
- Search procedures accept `@PageNumber` and `@PageSize` with defaults 1 and 20, capped at 100.
  Each returned row carries the scoped total. An empty page has no rows. Use the returned
  eight-byte `RowVer` on edits. Deactivate masters using `IsActive`. Employee and document
  removal preserves the underlying row. Initial employee creation writes an assignment
  history entry. A change in assignment requires its effective IST date.
- For shifts, times are local wall times. `EndsNextDay` distinguishes overnight shifts.
  `WeeklyOffMask` has Monday at bit 0 through Sunday at bit 6. NULL means unconfigured.
  No shift times, off days or policy values are seeded.
- Only supply encrypted envelopes and a key version for bank account numbers and PAN.
  Encryption and decryption belong to the trusted application with Key Vault integration.
  SQL stores bytes and cannot establish whether an arbitrary binary value is encrypted.
  Aadhaar input is restricted to four digits. Document procedures store opaque storage
  IDs, never file contents. Redact, validate and scan before registration. Release
  controls and protected reads are audited without storing sensitive values in the audit.
- For a self-service exit, omit the target employee ID. Explicit targets require exit
  management rights. Final settlement, account revocation and closure policy are deferred.
  No user, company, payroll configuration or statutory rate change is introduced by 004–010.

## 7. Phase 4 authentication and access

| Script | Responsibility |
|---|---|
| 011 | User and role versions, hashed single-use reset tokens, User.Manage for SuperAdmin, one-time administrator bootstrap |
| 012 | Credential checks, login with stale-hash protection, live family lookup, reset request and atomic password replacement |
| 013 | Paged account, role and permission queries, create and update operations, role membership, scoped grants and session revocation |

Run the deployment sequence above. Keep 001–010 unchanged. The [bootstrap helper](../hrms-backend/Initialize-Administrator.ps1) invokes the development CLI. The operator needs access to `dbo.usp_Administrator_Bootstrap`, outside the API's execution grants. Do not grant it to the runtime role. See the [setup instructions](../README.md).

The API resolves current grants from the signed subject and live refresh family on each authenticated request. Management procedures check the actor independently. Access edits require an eight-byte RowVer, reject self-assignment and protect the final active account with both management permissions. A disabled account loses sessions and pending reset links. Only the latest reset link remains open per account. The 010 rotation procedure commits family revocation before reporting reuse.

The [integration fixture](../hrms-backend/tests/Hrms.IntegrationTests/AccountFixture.sql) exists only on the test connection. Never deploy it as a migration. The replay check includes seed counts. After intentionally editing seeded roles, a replay of historical seed scripts may detect different grants. Investigate before deployment and preserve deliberate access restrictions.

## 8. Phase 5 workforce contracts

| Migration | Purpose |
|---|---|
| [014](../hrms-backend/database/014_organisation_search.sql) | Paged locations, departments and designations with active filter, literal search and allowlisted sorting |
| [015](../hrms-backend/database/015_employee_search.sql) | Scoped directory, profile, manager lookup and employment history with descriptive names |
| [016](../hrms-backend/database/016_employee_security.sql) | Validate protected date-of-birth edits against joining date inside the audited transaction |
| [017](../hrms-backend/database/017_document_management.sql) | Document versions, encrypted storage metadata, upload checks, scoped page and retrieval, audited retirement |

The new `_Page` procedures return a total as the first result set, then the selected rows. They preserve the total even on an empty page and reject invalid sort fields. Legacy `_Search` contracts remain available for the earlier SQL suite. Use the original 008/009 mutations for masters, employee records, protected rows and history. All API calls pass the authenticated user ID. Document registration repeats the permission checks made before scanning. Self and team readers see only released versions and need the corresponding Identity.Read scope for identity files.

Use [the Phase 5 guide](VERTICAL-SLICE.md) for routes, key management, file handling and the implementation pattern. The application never stores a filesystem path, original filename, secret key or unencrypted bank account in SQL. New encrypted files require a registered extension, version and size. Metadata from before 017 without usable encryption details cannot be downloaded. Recovery requires matching database, file and key backups.

## 9. Phase 6 attendance and leave

| Migrations | Purpose |
|---|---|
| 018–019 | Raw punches, corrections, period locks, closed day snapshots, leave configuration, requests, day allocations and ledger |
| 020–021 | Scoped grants, execute-only access on att and lv, transaction lock, schedule functions, collision and lock guards, paged organisation lookups |
| 022–023 | Server-clock punches, atomic JSON batches from parsed CSV, daily interpretation and regularisation workflow |
| 024–025 | Effective policies, posting, adjustments, available balance, request reservations, decisions and ledger reversals |
| 026–027 | Month snapshots, payroll claim, reopening safeguards and scoped calendar summaries and day detail |

Use the migration sequence at the top of this document. SQL compatibility level 160 or later is required for date generation and array validation. The [time demo](ATTENDANCE-LEAVE.md) is opt-in and outside the migration journal.

Time mutations share a transaction-owned application lock to serialise check-and-write operations with month close. A company's busiest periods may require finer-grained locks after profiling. Raw punches use UTC. Shift times are local, and work dates, policy dates and ledger dates are IST calendar dates. The leave day mask uses 1 for morning, 2 for afternoon and 3 for a full day. The posted ledger is append-only. Pending reservations consume availability before approval. Rows for approved use and cancellation are dated to the original working days.

Period locks have one active snapshot per calendar month. Payroll calls `att.usp_Period_Claim` inside the payroll transaction and references that exact PeriodLockId. The claim rolls back with a failed transaction. An unlock retains the earlier snapshot for audit.

## Phase 7 payroll

| Migration | Responsibility |
|---|---|
| 028 | Salary versions, tax declarations, review-only policy, permissions and run tables |
| 029 | Setup, salary changes, tax proof review and employee-scoped queries |
| 030 | Draft population, adjustments and transactional payroll input snapshot |
| 031 | Append-only revisions, maker history, independent review, lock and publication |
| 032 | Paged review, scoped payslips, deposits and locked reporting data |
| 033 | Empty arrays for absent correlated rows including days with no leave |
| 034 | ESI coverage history and period starts, verified policy enforcement and export completeness |

The payroll application lock serialises writes. `pay.usp_Run_Source` and `pay.usp_Run_Calculate` share a connection and transaction. SQL rechecks the exact source at calculation, approval and lock. Run snapshots retain encrypted statutory and bank fields. Keep the matching data key versions available during retention. Clients cannot supply a calculated batch. The database executor is a trusted API identity and must never be issued to end users.

See [payroll operations](PAYROLL.md) for permissions, safe trial runs, reporting boundaries and production checks.

## Phase 8 exits and reporting

| Migration | Responsibility |
|---|---|
| 035 | Extend the existing exit, clearance and history tables. Add category policies, provisional gratuity rules, linked settlements and grants |
| 036 | Scoped resignation decisions, notice dates, owner checks, exit closure, authentication cutoff and revocation |
| 037 | Exit, policy and checklist paging, eligible owner lookup and restricted statement access |
| 038 | Reconcile the final payroll result and earned ledger, enforce independent approval and debit earned leave on lock |
| 039 | Scoped workforce, attendance and payroll reports plus safe audit metadata |
| 040 | Per-permission dashboard queries |
| 041 | Encrypted authenticator enrollment, hashed recovery codes and verified session families |
| 042 | Financial history protection, manager scope, coded decisions and procedure grants |
| 043 | Privacy cases, notice and consent records, holds and officer decisions |
| 044 | Attendance paging, schedule filtering, payroll inputs, export limits and indexes |

Use the full migration runner. The current exit API writes through `hr.usp_Separation_Save`. Historical 009 procedures remain for legacy SQL fixtures. Settlement calculation takes a transaction-owned payroll lock then a time lock, reads the dated policy and locked wage month and rechecks the snapshot before persistence. Approval checks it again before the leave debit. A filtered unique index on each exit and payroll result allows replacement of a withdrawn revision and prevents duplicate active settlements.

Role scope is applied in SQL before report aggregation. The audit role receives procedure execution only. Keep raw audit JSON restricted. See [exit operations](EXITS-AND-REPORTS.md) for setup, reporting definitions and review requirements.
