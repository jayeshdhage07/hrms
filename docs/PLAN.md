# HRMS implementation plan · India, Maharashtra

**Phase 1 · Design for review**

One company, multiple locations. Business decisions are open. [Questions for the owner](#6-decisions-for-the-owner) must be answered before implementation. This document proposes a target design. Only the foundation in [001](../hrms-backend/database/001_foundation.sql), [002](../hrms-backend/database/002_procedures.sql) and [003](../hrms-backend/database/003_seed.sql) exists in the repository today.

## 1. Release scope

The MVP must let HR onboard a person, account for their working time, pay them, issue a payslip and complete an exit. An authorised reviewer must be able to trace a payment back to its inputs, rules and approvers.

| Area | MVP outcome |
|---|---|
| Authentication and role-based access control (RBAC) | Bootstrap the first administrator once, manage users and grants, sign in, refresh, sign out, change or reset a password, lock accounts and revoke sessions. |
| Organisation | Maintain company, locations, departments, designations, grades, reporting lines, shifts and weekly offs. Keep dated assignments for transfers. |
| Employee master | Create and search employees, maintain employment history and active status, and separate the work directory from protected identity, statutory and bank information. |
| Documents | Upload, classify, scan, download and retire employment documents. Track versions and access. Confirm required types and retention before rollout. |
| Attendance | Support web punches and biometric CSV imports as candidate inputs. Deduplicate punches, derive daily attendance by shift, resolve exceptions through regularisation and lock the payroll period. |
| Leave | Configure types and policies, post accruals and adjustments to a ledger, show balances, apply, approve, reject or cancel, and show a team calendar with minimal personal information. |
| Holidays | Maintain dated calendars by location, assign them to the appropriate workforce and use them with shifts and weekly offs in attendance and leave calculations. |
| Payroll | Maintain salary components, structures, employee assignments and tax declarations. Calculate earnings, loss of pay, arrears, deductions, employer contributions and net pay. Review exceptions, approve independently, lock and produce bank advice and registers. |
| Payslips | Generate a versioned PDF from approved results, publish it and allow authorised viewing and download. Preserve the original after corrections. |
| Exit and full-and-final (F&F) | Record resignation, notice, last working date and clearance. Reconcile unpaid earnings, leave encashment, gratuity and recoveries where applicable. Approve settlement through payroll, issue the statement and record closure. |
| Reports | Show permission-filtered dashboards, headcount, attrition, attendance, leave, payroll reconciliation and statutory registers. Offer scoped, masked CSV exports. |
| Audit | Record changes, decisions, sensitive reads and exports. Provide a searchable, read-only audit trail by actor, action, entity and time. |

**Later releases** include recruitment, performance management, expense claims and a native mobile app. The MVP includes a responsive web interface. Direct bank transfers and statutory filing integrations remain outside the proposed MVP pending a separate decision.

### How one payroll period closes

1. HR resolves attendance exceptions and leave conflicts, then locks the relevant period. Retain the shift, location and holiday assignments used for the calculation.
2. A preparer creates a draft for the selected population and period. Capture the input versions, applicable salary, declarations, statutory eligibility and rate references. Prevent duplicate inclusion in regular payroll and F&F.
3. Calculate gross earnings, deductions, employer amounts and net pay per person. Reconcile totals and flag exceptions. Missing or ambiguous applicable rules block calculation. Changed inputs invalidate an unapproved calculation.
4. A different authorised user reviews the calculated version and approves it. Enforce this in the database transaction even for multi-role users. The run progresses from **Draft → Calculated → Approved → Locked**. Freeze financial results at approval. Record locking and publication as separate events. Corrections enter a later run with a reference to the original.
5. Publish payslips and reconcile the register and masked bank advice to the approved totals. For an exit, link the settlement to the exit and its payroll result, track completion and revoke access according to the agreed exit policy.

**Statutory coverage for review.** Model provident fund and pension (EPF/EPS), associated employer charges, ESI, Maharashtra professional tax (PT), Maharashtra Labour Welfare Fund (LWF) and salary TDS. Distinguish employee deductions from employer expenses. Support tax regime choices, prior employment, exemptions, joiners, leavers and mid-period rate changes. Validate statutory bonus, gratuity and wage definitions with the payroll adviser. [Compliance notes](COMPLIANCE-IN-MH.md) and the seed rows are inputs for review. No rate, date, threshold or filing format is approved by this plan.

## 2. Architecture and data model

### Application architecture

Use one modular web API and one relational database. Keeping attendance locks, leave postings, payroll approvals and audit writes in the same transaction boundary simplifies reconciliation. Each domain owns its procedures and exposes a typed application service. The Angular client uses only the API.

```mermaid
flowchart TB
    Browser["HR, payroll, managers and employees"] --> Web["Angular 22 web app"]
    Web -->|"HTTPS /api/v1"| API["Hrms.Api · controllers and policies"]
    API --> App["Hrms.Application · validation and use cases"]
    App --> Domain["Hrms.Domain · rules and state transitions"]
    App --> Ports["Application interfaces"]
    Infra["Hrms.Infrastructure · adapters"] -. implements .-> Ports
    Infra -->|"Dapper · procedures only"| SQL[("SQL Server / Azure SQL")]
    SQL --> Audit[("audit.AuditLog in the same database")]
    Infra --> Store["Private document and payslip storage"]
    Infra --> Mail["Password reset email provider"]
    Infra --> Vault["Key Vault · managed identity in Azure"]
    API --> Telemetry["Health checks and OpenTelemetry"]
    Telemetry --> Insights["Application Insights"]
```

- **Application boundary.** Target .NET 10 controllers, nullable reference types, warnings as errors, FluentValidation, ProblemDetails, built-in OpenAPI and cancellation on all I/O. The API composes infrastructure. Domain has no dependency on SQL, HTTP or Angular. The dotted arrow shows interface implementation.
- **Deployment.** Develop with local SQL Server, private files outside the web root and user-secrets. Proposed Azure deployment uses Static Web Apps, App Service, Azure SQL, private Blob Storage and Key Vault with managed identity. Keep browser and API same-site for strict cookies. No cloud resources are needed for design.
- **Sessions.** Use ASP.NET Core PasswordHasher, login lockout and authentication rate limits. Keep the 15-minute access JWT in memory. Rotate a random 256-bit, seven-day refresh token on every use, storing only its SHA-256 hash. Reuse revokes the family. Use HttpOnly, Secure, SameSite=Strict cookies and validate Origin on cookie endpoints. Use expiring, single-use reset tokens and generic recovery responses.
- **Data protection.** Encrypt PAN and bank account numbers with keys protected by Key Vault. Persist only the last four Aadhaar digits, including in document workflows. Reject unredacted uploads that would violate this restriction. Mask sensitive data in the UI and exports. Never log PII, credentials, tokens or document contents.
- **Files.** Store metadata and an opaque storage key in SQL. Quarantine uploads until size, type and malware checks pass. Authorise each retrieval through the API. Reconcile failed uploads and orphaned files. Never expose a public blob URL.
- **Operations.** Keep structured ILogger telemetry separate from business audit. Record every create, update, delete, approval and read of salary or identity data, including downloads and exports. Record actor ID, action, entity ID, time, result and correlation ID without sensitive values. Commit database changes and their audit events atomically. Require an audit record before releasing protected data.

### Logical database ERD

Read the three views together. Repeated names denote the same entity. Solid lines show ownership or association, dotted lines indicate logical references. The rings mark optional ends and the forks mark many. These are target relationships, including proposed extensions to the [database catalogue](DATABASE.md). They do not assert that migrations have run.

#### People, organisation and access

```mermaid
erDiagram
    Company ||--o{ Location : operates
    Location ||--o{ Employee : hosts
    Department ||--o{ Employee : groups
    Designation ||--o{ Employee : classifies
    Grade o|--o{ Employee : grades
    Employee o|--o{ Employee : manages
    Employee ||--o{ EmploymentHistory : records
    Employee ||--o{ EmployeeDocument : owns
    Employee ||--o{ EmployeeBank : registers
    Employee ||--o{ EmployeeStatutory : declares
    Employee o|--o| AppUser : links
    AppUser ||--o{ UserRole : receives
    Role ||--o{ UserRole : assigns
    Role ||--o{ RolePermission : grants
    Permission ||--o{ RolePermission : defines
    AppUser ||--o{ RefreshToken : rotates
    AppUser ||--o{ PasswordResetToken : requests
    AppUser o|..o{ AuditLog : acts
```

#### Time, holidays and leave

```mermaid
erDiagram
    Location ||--o{ HolidayCalendar : maintains
    HolidayCalendar ||--o{ Holiday : contains
    Employee ||--o{ ShiftAssignment : works
    Shift ||--o{ ShiftAssignment : schedules
    Employee ||--o{ AttendancePunch : records
    Employee ||--o{ AttendanceDay : accumulates
    AttendanceDay o|--o{ AttendancePunch : reconciles
    AttendanceDay ||--o{ RegularizationRequest : receives
    PeriodLock o|--o{ AttendanceDay : freezes
    LeaveType ||--o{ LeavePolicy : configures
    Employee ||--o{ LeaveAssignment : receives
    LeavePolicy ||--o{ LeaveAssignment : applies
    LeaveAssignment ||--o{ LeaveRequest : governs
    LeaveAssignment ||--o{ LeaveLedger : tracks
    LeaveRequest o|--o{ LeaveLedger : posts
```

#### Pay, statutory inputs and exit

```mermaid
erDiagram
    SalaryStructure ||--|{ StructureComponent : includes
    SalaryComponent ||--o{ StructureComponent : defines
    Employee ||--o{ EmployeeSalary : earns
    SalaryStructure ||--o{ EmployeeSalary : assigns
    Employee ||--o{ TaxDeclaration : submits
    AppUser ||--o{ PayrollRun : prepares
    AppUser o|--o{ PayrollRun : approves
    PayrollRun ||--o{ PayrollRunEmployee : contains
    Employee ||--o{ PayrollRunEmployee : receives
    PayrollRunEmployee ||--o{ PayrollInput : snapshots
    PeriodLock o|..o{ PayrollInput : supplies
    EmployeeSalary o|..o{ PayrollInput : values
    TaxDeclaration o|..o{ PayrollInput : informs
    PayrollRunEmployee ||--o{ PayrollLine : itemises
    SalaryComponent o|--o{ PayrollLine : describes
    PayrollLine ||--o{ AppliedRate : uses
    StatutoryRate ||--o{ AppliedRate : determines
    PayrollRunEmployee ||--o{ Payslip : generates
    Employee ||--o{ ExitRequest : initiates
    ExitRequest ||--o{ ClearanceItem : requires
    ExitRequest ||--o| FinalSettlement : triggers
    FinalSettlement o|--o{ PayrollRunEmployee : reconciles
```

| Ownership | Design notes |
|---|---|
| `org`, `hr` | Current employee record plus effective-dated employment history. Preserve previous locations, managers and assignments. Prevent circular reporting lines. Documents, bank and statutory data have separate access paths. Exit and clearance belong to HR. |
| `auth`, `audit` | A user may be unlinked to an employee. An employee links to at most one user. Scope belongs to each grant. Keep audit events append-only, including events without a signed-in actor. |
| `att`, `lv` | Keep raw punches separate from interpreted days. Propose dated shift and leave assignments. Each leave ledger entry records a credit, debit or reversal. Enforce idempotent imports, decisions and postings. |
| `pay` | Propose a structure-component join, versioned payroll inputs, applied-rate references and settlement records. Enforce a unique run/employee pair. Keep the original result and later adjustments identifiable. |
| Across schemas | Use Unicode text, identity keys, indexed foreign keys, creation/modification metadata and `RowVer` for concurrent edits. Retain history. Use C# decimal and SQL DECIMAL(18,2) for money, UTC timestamps displayed in IST, IST business dates and an April–March financial year. |

Follow numbered, forward-only, rerunnable scripts tracked in `dbo.SchemaVersion`. Add missing schemas, scope metadata, audit columns and indexes in later scripts. The application database principal receives execute rights only on required procedures. Reports read through scoped procedures.

## 3. API and permission catalogue

All paths below are relative to `/api/v1`. Braces are identifiers. Each comma-separated operation in a row has the same permission unless the row lists alternatives. A slash between permission names means **any one** with matching scope. A permission grants only the fields and rows described for that operation.

- Deny by default. Only the identified sign-in, recovery and cookie operations have explicit exceptions. Bootstrap the first SuperAdmin once from a protected secret, without a public registration endpoint.
- Derive the actor from the validated access token. Resolve the active user, employee link and current grants server-side. The API and stored procedure must both enforce access. Apply the same filters to totals, searches, nested records, batch actions, downloads and exports.
- Page every list on the server, at most 100 records per page, with stable ordering and scoped totals. Validate filters, date ranges, file types and allowed sort fields. Require concurrency versions for edits and decisions. Return ProblemDetails for errors, including 401 for missing authentication, 403 for denied access and 409 for conflicting changes.
- Use separate permissions for pay data, identity details and ordinary directory fields. Never accept a requested employee ID as proof of ownership. For self-service creation the server derives the employee from the actor.

### Authentication, accounts and organisation

| Module | Method and path | Required permission or credential |
|---|---|---|
| Auth | `POST /auth/login`, `POST /auth/forgot-password` | Anonymous, rate limited |
| Auth | `POST /auth/reset-password` | Valid single-use reset token |
| Auth | `POST /auth/refresh`, `POST /auth/logout` | Refresh cookie and validated Origin, revoke on logout |
| Auth | `GET /auth/me`, `POST /auth/change-password` | Authenticated self, current password for change |
| Access | `GET /users`, `GET /users/{id}`, `POST /users`, `PATCH /users/{id}`, `POST /users/{id}/revoke-sessions` | `User.Manage` |
| Access | `GET /roles`, `GET /permissions`, `POST /roles`, `PUT /roles/{id}/permissions`, `PUT /users/{id}/roles` | `Role.Manage` |
| Organisation | `GET /company`, `GET /{master}`, `GET /{master}/{id}` | `Org.Read` |
| Organisation | `PATCH /company`, `POST /{master}`, `PATCH /{master}/{id}` | `Org.Manage` |
| Organisation | `GET /shift-assignments`, `POST /shift-assignments`, `PATCH /shift-assignments/{id}` | `Org.Manage` |

Here `{master}` expands only to `locations`, `departments`, `designations`, `grades` and `shifts`. Each resource has its own typed contract. Organisation reads expose reference data only. Deactivate referenced master records to preserve history.

### Employees and documents

| Module | Method and path | Required permission |
|---|---|---|
| Employees | `GET /employees`, `GET /employees/{id}` | `Employee.Read.Own` / `Employee.Read.Team` / `Employee.Read.All` |
| Employees | `POST /employees`, `PATCH /employees/{id}`, `DELETE /employees/{id}` (soft delete) | `Employee.Write` |
| Employees | `GET /employees/{id}/history` | `History.Read` |
| Employees | `POST /employees/{id}/history` | `Employee.Write` |
| Protected details | `GET /employees/{id}/identity`, `GET /employees/{id}/statutory`, `GET /employees/{id}/bank` | `Identity.Read` |
| Protected details | `PUT /employees/{id}/identity`, `PUT /employees/{id}/statutory`, `PUT /employees/{id}/bank` | `Identity.Manage` |
| Documents | `GET /employees/{id}/documents`, `GET /documents/{id}/content` | `Document.Read` |
| Documents | `POST /employees/{id}/documents`, `DELETE /documents/{id}` (retire) | `Document.Manage` |

The directory returns work details only. Protected fields cannot be set through ordinary employee edits. Employee document reads are limited to items released to that employee. Salary documents use payslip permissions. Identity documents additionally require `Identity.Read`.

### Attendance, leave and holidays

| Module | Method and path | Required permission |
|---|---|---|
| Attendance | `GET /attendance/days`, `GET /attendance/days/{id}`, `GET /attendance/regularisations` | `Attendance.Read` |
| Attendance | `POST /attendance/check-in`, `POST /attendance/check-out` | `Attendance.Punch` |
| Attendance | `POST /attendance/imports`, `GET /attendance/imports/{id}`, `POST /attendance/periods/{id}/lock` | `Attendance.Manage` |
| Attendance | `POST /attendance/regularisations` | `Attendance.Request` |
| Attendance | `POST /attendance/regularisations/{id}/approve`, `POST /attendance/regularisations/{id}/reject` | `Attendance.Approve` |
| Leave | `GET /leave/types`, `GET /leave/balances`, `GET /leave/ledger`, `GET /leave/requests`, `GET /leave/requests/{id}` | `Leave.Read` |
| Leave | `GET /leave/calendar` | `Leave.Calendar` |
| Leave | `POST /leave/requests`, `POST /leave/requests/{id}/cancel` | `Leave.Apply` |
| Leave | `POST /leave/requests/{id}/approve`, `POST /leave/requests/{id}/reject` | `Leave.Approve` |
| Leave | `POST /leave/types`, `PATCH /leave/types/{id}`, `GET /leave/policies`, `POST /leave/policies`, `PATCH /leave/policies/{id}` | `Leave.Manage` |
| Leave | `POST /leave/assignments`, `POST /leave/accruals`, `POST /leave/adjustments` | `Leave.Manage` |
| Holidays | `GET /holiday-calendars`, `GET /holiday-calendars/{id}/holidays` | `Holiday.Read` |
| Holidays | `POST /holiday-calendars`, `POST /holiday-calendars/{id}/holidays`, `PATCH /holidays/{id}`, `DELETE /holidays/{id}` | `Holiday.Manage` |

The team calendar returns absence dates and availability only. Keep medical reasons and supporting documents out of general team views. A cancellation reverses any prior ledger posting exactly once and respects the period lock.

### Payroll, payslips and exits

| Module | Method and path | Required permission |
|---|---|---|
| Payroll setup | `GET /payroll/{catalogue}`, `GET /payroll/{catalogue}/{id}`, `POST /payroll/{catalogue}`, `PATCH /payroll/{catalogue}/{id}` | `Payroll.Configure` |
| Salary | `GET /employees/{id}/salaries`, `POST /employees/{id}/salaries` | `Salary.Manage` |
| Tax | `GET /tax-declarations`, `GET /tax-declarations/{id}` | `Tax.Read` |
| Tax | `POST /tax-declarations`, `PATCH /tax-declarations/{id}`, `POST /tax-declarations/{id}/submit` | `Tax.Submit` |
| Tax | `POST /tax-declarations/{id}/review` | `Tax.Review` |
| Payroll | `GET /payroll/runs`, `GET /payroll/runs/{id}`, `GET /payroll/runs/{id}/employees`, `GET /payroll/results/{id}/lines` | `Payroll.Read` |
| Payroll | `POST /payroll/runs`, `POST /payroll/runs/{id}/calculate`, `POST /payroll/runs/{id}/adjustments` | `Payroll.Prepare` |
| Payroll | `POST /payroll/runs/{id}/approve`, `POST /payroll/runs/{id}/reject`, `POST /payroll/runs/{id}/lock` | `Payroll.Approve` |
| Payroll | `GET /payroll/runs/{id}/bank-advice` | `Payroll.Export` |
| Payslips | `POST /payroll/runs/{id}/publish-payslips` | `Payslip.Publish` |
| Payslips | `GET /payslips`, `GET /payslips/{id}`, `GET /payslips/{id}/pdf` | `Payslip.Read` |
| Exit | `GET /exits`, `GET /exits/{id}`, `GET /exits/{id}/clearances` | `Exit.Read` |
| Exit | `POST /exits` (own resignation) | `Exit.Request` |
| Exit | `POST /employees/{id}/exits`, `PATCH /exits/{id}`, `POST /exits/{id}/clearances`, `POST /exits/{id}/close` | `Exit.Manage` |
| Exit | `POST /exits/{id}/clearances/{itemId}/complete` | `Exit.Clear` |
| F&F | `POST /exits/{id}/settlements`, `POST /settlements/{id}/calculate` | `Payroll.Prepare` |
| F&F | `GET /settlements/{id}`, `GET /settlements/{id}/statement` | `Settlement.Read` |
| F&F | `POST /settlements/{id}/publish` (approved result only) | `Settlement.Publish` |

`{catalogue}` expands to `components`, `structures` and `statutory-rates`. Preserve historical versions. F&F calculation creates a linked payroll result. Its approval uses the payroll run endpoint and the same independent checker. HR sees clearance and completion status through exit APIs. Own payslips and settlement statements are available only after publication.

### Reports and audit

| Module | Method and path | Required permission |
|---|---|---|
| Dashboard | `GET /dashboard` | Authenticated self, each widget requires its source permission |
| Workforce reports | `GET /reports/headcount`, `GET /reports/attrition` | `Report.Workforce` |
| Time reports | `GET /reports/attendance`, `GET /reports/leave` | `Report.Time` |
| Payroll reports | `GET /reports/payroll`, `GET /reports/statutory/{register}` | `Report.Payroll` |
| Export | `POST /reports/exports`, `GET /reports/exports/{id}/content` | `Report.Export` **and** the selected report permission |
| Audit | `GET /audit/events`, `GET /audit/events/{id}` | `Audit.Read` |

Allow only registered report types. Proposed registers cover PF, ESI, PT, LWF and TDS data. Confirm applicable forms before implementation. Exports inherit the narrower scope, bind to the requester and recheck access at download. Neutralise spreadsheet formulas in CSV fields. Do not expose raw audit details containing protected data.

## 4. Proposed permission matrix

**O** = own linked employee. **T** = direct reports through `ManagerId`. **A** = across the company for that action only. **O+T** = both. **—** = denied. For shared configuration, A means company-wide reference data. Every listed permission in a row receives the indicated scope. Session actions are available to each active account as described above.

| Permission | SuperAdmin | HRAdmin | PayrollAdmin | Manager | Employee |
|---|:---:|:---:|:---:|:---:|:---:|
| `User.Manage`, `Role.Manage`, `Audit.Read` | A | — | — | — | — |
| `Org.Read`, `Holiday.Read` | A | A | A | A | A |
| `Org.Manage`, `Holiday.Manage` | — | A | — | — | — |
| `Employee.Read.All` | A | A | A | — | — |
| `Employee.Read.Team` | — | — | — | T | — |
| `Employee.Read.Own` | — | — | — | O | O |
| `Employee.Write` | A | A | — | — | — |
| `History.Read` | — | A | — | O | O |
| `Identity.Read` | — | A | A | O | O |
| `Identity.Manage`, `Document.Manage` | — | A | — | — | — |
| `Document.Read` | — | A | — | O | O |
| `Attendance.Read` | — | A | — | O+T | O |
| `Attendance.Punch`, `Attendance.Request` | — | — | — | O | O |
| `Attendance.Manage`, `Leave.Manage` | — | A | — | — | — |
| `Attendance.Approve`, `Leave.Approve` | — | A | — | T | — |
| `Leave.Read`, `Leave.Calendar` | — | A | — | O+T | O |
| `Leave.Apply` | — | — | — | O | O |
| `Payroll.Configure`, `Salary.Manage` | — | — | A | — | — |
| `Tax.Read` | — | — | A | O | O |
| `Tax.Submit` | — | — | — | O | O |
| `Tax.Review` | — | — | A | — | — |
| `Payroll.Read`, `Payroll.Prepare` | — | — | A | — | — |
| `Payroll.Approve`, `Payroll.Export`, `Payslip.Publish`, `Settlement.Publish` | — | — | A | — | — |
| `Payslip.Read`, `Settlement.Read` | — | — | A | O | O |
| `Exit.Read` | — | A | A | O+T | O |
| `Exit.Request` | — | — | — | O | O |
| `Exit.Manage` | — | A | — | — | — |
| `Exit.Clear` | — | A | — | T | — |
| `Report.Workforce`, `Report.Time` | — | A | — | T | — |
| `Report.Payroll` | — | — | A | — | — |
| `Report.Export` | — | A | A | — | — |

**Enforcement and seed alignment**

- Keep the ten existing permission codes and grants in [003_seed.sql](../hrms-backend/database/003_seed.sql). The other codes and per-grant scopes are design proposals. Add a scope to each role-permission grant in a later migration. In particular, the existing `Leave.Approve` code alone cannot distinguish HR from a manager. Return effective permissions with scopes at sign-in and on access refresh.
- Combine scopes only for the same permission. A manager with company-wide directory access still has team-only leave approval. Grant Employee separately to an administrator needing self-service. An unlinked account gets no own or team rows. Require an explicit own grant in employee search where the foundation currently includes the actor automatically.
- No role bypasses policy. Prevent unreviewed self-escalation in access administration. An actor who prepared or changed a calculation cannot approve that version, including F&F. Keep the maker history when a different operator recalculates. Two distinct authorised people are needed. Block self-approval of leave and attendance requests in the proposed workflow.
- Scope limits rows. Field restrictions still apply. Payroll receives only the identity and exit fields needed for pay. HR and managers do not receive employee pay through employee, exit, calendar or report endpoints. Clearance applies only to assigned checklist items.

## 5. Angular modules and routes

Use Angular 22, strict TypeScript 6.0, NgModules only. `AppModule` hosts the shell and `AppRoutingModule`. Import `CoreModule` once for authentication, typed HTTP services, interceptors, guards and single-flight refresh. `SharedModule` holds reusable presentational declarations and Material exports. All components, directives and pipes explicitly set `standalone: false`, including generator defaults.

Each feature below loads through `loadChildren` and owns its corresponding routing module, for example `LeaveModule` and `LeaveRoutingModule`. Paths in a row share the stated base. Guards control navigation and menus. API policies and database scope remain authoritative.

| Lazy feature | Base | Child paths | Entry and action checks |
|---|---|---|---|
| AuthModule | `/auth` | `login`, `forgot-password`, `reset-password`, `change-password` | Recovery and login public, change password signed in |
| DashboardModule | `/dashboard` | overview | Signed in, filter widgets by source permissions |
| AccessModule | `/access` | `users`, `users/:id`, `roles`, `roles/:id` | `User.Manage` or `Role.Manage` per screen |
| OrganisationModule | `/organisation` | `company`, `locations`, `departments`, `designations`, `grades`, `shifts`, `assignments` | `Org.Read`, assignments and edits require `Org.Manage` |
| EmployeeModule | `/employees` | list, `me`, `new`, `:id`, `:id/history`, `:id/identity`, `:id/bank` | Applicable employee read grant, `Employee.Write` for edits, `History.Read` or `Identity.Read` for protected tabs |
| DocumentModule | `/documents` | `me`, `employee/:id`, `:id/view` | `Document.Read`, `Document.Manage` for upload and retirement |
| AttendanceModule | `/attendance` | `days`, `punch`, `regularisations`, `approvals`, `imports`, `locks` | `Attendance.Read`, `Attendance.Punch`, `Attendance.Request`, `Attendance.Approve` or `Attendance.Manage` by action |
| LeaveModule | `/leave` | `balances`, `requests`, `apply`, `approvals`, `calendar`, `policies` | `Leave.Read`, `Leave.Apply`, `Leave.Approve`, `Leave.Calendar` or `Leave.Manage` by screen |
| HolidayModule | `/holidays` | calendars, `:id`, `:id/edit` | `Holiday.Read`, edits require `Holiday.Manage` |
| PayrollModule | `/payroll` | `setup`, `salaries`, `declarations`, `runs`, `runs/:id`, `runs/:id/review` | `Payroll.Configure`, `Salary.Manage`, `Tax.Read` or `Payroll.Read` by screen. Check submit, review, prepare, approve, export and publication separately. |
| PayslipModule | `/payslips` | list, `:id` | `Payslip.Read` |
| ExitModule | `/exits` | list, `request`, `:id`, `:id/clearance`, `:id/settlement` | `Exit.Read`, `Exit.Request`, `Exit.Manage`, `Exit.Clear` or `Settlement.Read` per screen. Calculation requires `Payroll.Prepare` and publication requires `Settlement.Publish`. |
| ReportModule | `/reports` | `headcount`, `attrition`, `attendance`, `leave`, `payroll`, `statutory` | Match `Report.Workforce`, `Report.Time` or `Report.Payroll`. Exports also require `Report.Export`. |
| AuditModule | `/audit` | `events`, `events/:id` | `Audit.Read` |

Route `/` to the dashboard, unauthenticated users to login, forbidden routes to `/403` and unmatched paths to a not-found view. Match static paths before parameters. Use zoneless OnPush rendering with signals or the async pipe, typed reactive forms, SCSS, Angular Material and lifecycle-safe subscriptions. Provide keyboard navigation and loading, empty, validation and error states.

## 6. Decisions for the owner

### Working assumptions

- One legal employer with multiple locations, initially in Maharashtra. The company is the outer access boundary. Confirm any additional states, registrations or location-specific HR teams.
- The five roles and direct-report relationship follow the seed data. The access extensions, self-service assignments and approval routing above need owner confirmation.
- A responsive browser application is the initial channel. The attendance source, policy values, salary formulas, shift schedules and payroll capacity are undecided.

### Business questions

Please answer **1–6** first. A sample schedule or anonymised policy can replace a long description. Use “undecided” where needed.

| # | Decision | What we need from you | What it determines |
|---|---|---|---|
| 1 | Pay cycle | What are the pay frequency, period start and end, attendance cutoff, pay date and rules for off-cycle corrections? Do locations differ? | Period locks, arrears and release schedule |
| 2 | Attendance source | Web punches, biometric CSV, device API, manual entry or a mix? Which source wins on conflict? Can you share anonymised column names and device time zone? | Import design, duplicate handling and reconciliation |
| 3 | Leave policy | Which types, eligibility, leave year, accrual, carry-forward, expiry and encashment rules apply? Are half days, negative balances or sandwich rules allowed? Who approves? | Ledger, leave validation, loss of pay and F&F |
| 4 | Salary structure | What components make up CTC, gross and net pay? How do you handle proration, unpaid days, overtime, incentives, reimbursements, rounding and recoveries? Can you share an anonymised salary breakup? | Calculation order, wage bases and reconciliation examples |
| 5 | Employees and locations | How many employees and locations are active and expected next year? Which cities, states, employment categories and registrations are involved? Does HR need location-restricted access? | Capacity, configuration, applicable rule sets and whether another scope is needed |
| 6 | Company shift timings | For each location, what are start/end times, breaks, weekly offs, rotations, overnight shifts, grace periods, late/half-day rules, overtime approvals and holiday calendars? | Workday boundaries, attendance and paid days |

Before payroll or sensitive workflows go live, also identify the independent preparer and checker, backup approvers, the statutory adviser, document retention owner, exit clearance owners, notice and settlement rules, and how leavers receive final statements after access ends. Confirm which proposed grants need changing, particularly payroll access to identity data and HR authority across locations.

### Risks and checks before release

| Risk | Control and evidence required |
|---|---|
| Incorrect or incomplete statutory configuration | Obtain written adviser confirmation of applicability, effective dates, exclusions, wage bases, thresholds and reporting formats. Resolve the PF transition, ESI and LWF uncertainties in the compliance notes. Seeded rows omit income-tax rules. Fail closed for missing or conflicting rules. |
| Incorrect pay or duplicate settlement | Before payroll implementation, present a calculation specification and ten worked examples for approval. Include thresholds, wage adjustments, PT/LWF variations, TDS regimes, joiners, leavers, loss of pay and arrears. Convert approved examples into tests and reconcile a trial run to approved payroll figures. |
| Insufficient separation of duties | Confirm two distinct payroll actors and backups. Test self-approval, role changes, parallel approval attempts and adjustments after approval. Block release if independence cannot be demonstrated. |
| Incorrect attendance or leave | Test overnight shifts, duplicate imports, missing punches, overlapping requests, half days, holidays, policy changes, negative balances, reversals and locked periods. |
| Cross-employee disclosure | Test 401, 403, own/team/all access, unlinked users, manager changes, combined roles, guessed IDs, exports and protected downloads. Verify redaction and sensitive-read audits. |
| Sensitive documents or data loss | Confirm retention, redaction and deletion policies. Test quarantine, denied downloads, key recovery, backups and a restore covering database and private files. |
| Foundation and environment gaps | Review the current scripts before migration. Verify clean application and safe reruns. The last local check identified SQL Server Enterprise Evaluation. Confirm a Developer or Express environment before relying on it for ongoing development. |

**Decision point.** Pause here for the owner's answers. Record agreed decisions and remaining unknowns before proposing the next phase. No application implementation, data migration or deployment is authorised by this plan.
