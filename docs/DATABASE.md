# Database guidelines (SQL Server locally, Azure SQL in cloud)

## 1. Create the database

### Local (SSMS)
SSMS is only a client. You also need an engine: SQL Server 2025 Developer (or Express).
Connect in SSMS, then run:
```sql
CREATE DATABASE HRMS_Dev;
ALTER DATABASE HRMS_Dev SET READ_COMMITTED_SNAPSHOT ON;
```
Select `HRMS_Dev` in the database dropdown, then run `001`, `002`, `003` from
`hrms-backend/database/` in that order.

With sqlcmd (Windows auth):
```
sqlcmd -S localhost -d HRMS_Dev -E -C -b -i 001_foundation.sql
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
```sql
CREATE USER [<app-service-name>] FROM EXTERNAL PROVIDER;   -- its managed identity
CREATE ROLE app_executor;
GRANT EXECUTE ON SCHEMA::auth TO app_executor;
GRANT EXECUTE ON SCHEMA::hr   TO app_executor;
-- add each new schema that has procedures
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
- Runner records each file in `dbo.SchemaVersion`.

## 5. Table catalogue
| Schema | Tables |
|---|---|
| org | Company, Location, Department, Designation, Grade, Shift, HolidayCalendar, Holiday |
| hr | Employee, EmployeeStatutory, EmployeeBank, EmployeeDocument, EmploymentHistory, ExitRequest |
| att | AttendancePunch, AttendanceDay, RegularizationRequest, PeriodLock |
| lv | LeaveType, LeavePolicy, LeaveLedger, LeaveRequest |
| pay | SalaryComponent, SalaryStructure, EmployeeSalary, TaxDeclaration, StatutoryRate, PayrollRun, PayrollRunEmployee, PayrollLine, Payslip |
| auth | AppUser, Role, Permission, UserRole, RolePermission, RefreshToken, PasswordResetToken |
| audit | AuditLog |

Scripts 001-003 create the foundation subset. Later phases add the rest.
Approved payroll rows are never updated; corrections go in a later run.
