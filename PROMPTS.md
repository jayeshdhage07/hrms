# HRMS: Codex prompts

## Setup (once)
1. Unzip so that `AGENTS.md` sits in your workspace root, e.g. `D:\Projects\hrms\AGENTS.md`.
2. In that folder run `git init` (Codex uses the git root to find `AGENTS.md`).
3. Open the folder in VS Code, open Codex, paste Phase 0.
4. Paste one phase at a time. Review and commit before the next. Start a new Codex chat per phase.

---

## Phase 0 - Prerequisites
```
Read AGENTS.md and everything in docs/. Do not write application code.
Run ./check-prereqs.ps1 and show the results as a table: tool, required, found, status, fix.
Also confirm that a SQL Server ENGINE is reachable (SSMS alone is only a client).
Propose install commands for anything missing, but do not run them without my approval.
Stop when done.
```

## Phase 1 - Design only (no code)
```
Act as solution architect for this HRMS (India, Maharashtra). Create docs/PLAN.md with:
1. MVP scope: auth/RBAC, organisation, employee master, documents, attendance, leave, holidays,
   payroll with statutory deductions, payslips, exit and full-and-final, reports, audit.
   List recruitment, performance, expenses and mobile as later releases.
2. Architecture diagram and database ERD (Mermaid).
3. API list per module with the required permission.
4. Permission matrix for SuperAdmin, HRAdmin, PayrollAdmin, Manager, Employee, with data scope.
5. Angular module and route map.
6. Risks, assumptions, and open business questions for me (pay cycle, attendance source,
   leave policy, salary structure, number of employees and locations, company shift timings).
No code. Wait for my answers.
```

## Phase 2 - Scaffold
```
Phase 2: scaffold only.
Front-end: create hrms-front-end with Angular 22 using `npx @angular/cli@22 new hrms-front-end
--no-standalone --routing --style=scss --ssr=false` (check flags with --help first). Set standalone:false
in angular.json schematics. Add Angular Material, CoreModule, SharedModule, a layout shell, one lazy
feature module as an example, environment files and a dev proxy to the API.
Back-end: create hrms-backend with a .NET 10 solution and the projects in AGENTS.md, ProblemDetails,
OpenAPI, health check, logging, a global authorize fallback policy and a test project that runs.
Add .gitignore, .editorconfig and README run steps. The solution must also open in Visual Studio 2026.
Build and test both. Show output.
```

## Phase 3 - Database
```
Phase 3: database, following docs/DATABASE.md.
Review hrms-backend/database/001-003 and report any errors before changing them.
Run them on my local SQL Server (ask me for the server name), then run them again to prove they are
idempotent. Add a script runner that records applied scripts in dbo.SchemaVersion.
Add 004+ scripts for the remaining organisation and employee tables and procedures, following the
same conventions. Show row counts for roles, permissions and statutory rates.
```

## Phase 4 - Authentication and RBAC
```
Phase 4: authentication and role-based authorization, end to end.
API: login, refresh (rotation + reuse detection), logout, change password, forgot/reset password
(expiring single-use token; email behind an interface), user and role management, permission policies,
rate limiting, one-time first-SuperAdmin bootstrap that reads the password from user-secrets.
Angular: login, auth interceptor with single-flight refresh, AuthGuard, PermissionGuard,
*hasPermission directive (standalone:false), menu filtered by permission, 403 page.
Tests: wrong password, lockout, expired token, reused refresh token, 401, 403, cross-user access.
```

## Phase 5 - Organisation and employee master (the template for later modules)
```
Phase 5: locations, departments, designations, employee CRUD, reporting manager, statutory details,
bank details (encrypted), document upload (local storage behind an interface, Azure Blob later),
employment history. Server-side search, sort, paging. Enforce All/Team/Self scope in the procedures.
Make this a clean vertical slice; later modules must copy its structure.
```

## Phase 6 - Attendance, leave, holidays
```
Phase 6: shifts, weekly offs, holiday calendar per location, web check-in/out, CSV import from a
biometric device, regularisation with approval, configurable leave types and accrual policy, leave
balance ledger, apply/approve/cancel, team calendar, month lock before payroll.
No leave rules hard-coded. Test overlaps, half days, sandwich rule on/off, negative balance, month edges.
```

## Phase 7 - Payroll (highest risk)
```
Phase 7: payroll for Maharashtra, following docs/COMPLIANCE-IN-MH.md.
First give me a written calculation spec with 10 worked examples (PF above and below ceiling,
ESI threshold, 50% wage add-back, PT male/female/February, LWF June/December, joiner, leaver,
loss of pay, arrears, TDS new and old regime). WAIT for my approval.
Then build: salary components and structures, tax declarations, payroll run states
Draft > Calculated > Approved > Locked (maker-checker, immutable after lock), payslip PDF,
bank advice export, PF/ESI/PT/LWF registers, TDS data for Form 138 and Form 130.
Each approved example becomes an automated test.
```

## Phase 8 - Exit, reports, dashboard
```
Phase 8: resignation and notice period, clearance checklist, full-and-final settlement (leave
encashment, gratuity, recoveries), role-based dashboards, headcount/attrition/attendance/payroll
reports with CSV export (guard against CSV formula injection), audit log viewer.
```

## Phase 9 - Hardening
```
Phase 9: review the whole repo against AGENTS.md and OWASP ASVS. List findings by severity with file
and line. Check IDOR, data scope, token handling, file upload, injection, PII in logs, CORS, security
headers, dependency vulnerabilities (npm audit, dotnet list package --vulnerable), indexes on slow
queries, and a DPDP readiness checklist. Fix only after I approve the list.
```

## Phase 10 - Azure deployment
```
Phase 10: deploy to Azure, region Central India. Give me the plan and a monthly cost estimate first.
Resources: Static Web Apps (Angular), App Service Linux .NET 10 (API), Azure SQL Database, Key Vault,
Blob Storage, Application Insights. Managed identity for SQL, Key Vault and Blob; no passwords.
The refresh cookie must stay same-site: use a Static Web Apps linked backend (Standard plan) or
custom domains app.<domain> and api.<domain>. Default azurestaticapps.net + azurewebsites.net will
not work with SameSite=Strict.
Deliver Bicep under /infra, GitHub Actions with OIDC (dev and prod, manual approval for prod),
database script step, smoke tests, backup/restore and rollback notes.
```

---

## Resume after a break
```
Read AGENTS.md and docs/PROGRESS.md. Check the code matches the progress notes (build and test).
Tell me the current state and the next step. Do not change anything yet.
```

## Review any phase
```
Review the last phase as a strict senior reviewer. Report bugs, security gaps and rule violations
with file and line, ordered by severity. Say plainly what you did not verify.
```
