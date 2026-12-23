# HRMS (India / Maharashtra) - rules for Codex

## Project
HRMS built from scratch. Assumption: one company, multiple locations (not multi-tenant SaaS).
Read before any work: `docs/DATABASE.md`, `docs/COMPLIANCE-IN-MH.md`, `docs/PROGRESS.md` (if present).

```
/                     git root (this file)
  hrms-front-end/     Angular
  hrms-backend/       .NET solution
    database/         numbered T-SQL scripts
    src/  tests/
  docs/
```

## Working method
- Do ONE phase at a time. Before coding, list the files and approach, then wait for "go".
- After a phase: build, run tests, show the real output, update `docs/PROGRESS.md`, propose a commit message, stop.
- Verify CLI flags with `--help` and package versions from the registry. Do not rely on memory.
- Never claim something works if you did not run it. Never disable a test or security check to get a pass.
- Never invent statutory values or business rules. Ask.
- Ask before installing software, creating Azure resources, or running destructive SQL.

## Front-end
- Angular 22, TypeScript 6.0 (strict), Node 24 LTS (24.15.0+).
- NgModules ONLY. No standalone components, directives or pipes.
  - Create with `--no-standalone`; every declaration has `standalone: false`.
  - Set `standalone: false` for component/directive/pipe in `angular.json` schematics.
- AppModule, CoreModule (singletons, interceptors, guards; imported once), SharedModule (presentational),
  one lazy-loaded feature module per domain with its own routing module (`loadChildren`).
- The app is zoneless and OnPush by default. Template state must be signals or `async` pipe.
  Do not add zone.js. Do not rely on mutating plain fields after async calls.
- Typed Reactive Forms, Angular Material, SCSS, `takeUntilDestroyed`, no nested subscribes, no `any`.
- HTTP only through typed services. Handle loading, empty and error states. Responsive and keyboard accessible.

## Back-end
- .NET 10 (LTS) Web API, controllers, nullable enabled, warnings as errors.
- Projects: Hrms.Api, Hrms.Application, Hrms.Domain, Hrms.Infrastructure, Hrms.UnitTests,
  Hrms.IntegrationTests. Dependencies point inward.
- Data access: Dapper + stored procedures only. No inline SQL, no EF migrations.
- FluentValidation, ProblemDetails for all errors, built-in OpenAPI, `/api/v1` routes,
  CancellationToken on all I/O, server-side paging on every list (max 100).
- ILogger structured logs, OpenTelemetry to Application Insights, health checks.
- No packages that need a paid licence (e.g. MediatR, AutoMapper, FluentAssertions 8+). Check licences.
- Microsoft.Data.SqlClient 7+ with Entra auth also needs Microsoft.Data.SqlClient.Extensions.Azure
  (same version).

## Security (non-negotiable)
- Hash passwords with ASP.NET Core `PasswordHasher<T>`. Lockout plus rate limiting on auth endpoints.
- Access JWT: 15 minutes, held in memory only. Refresh token: random 256-bit, 7 days, only its SHA-256
  hash in DB, HttpOnly + Secure cookie, rotated on every use, reuse revokes the whole token family.
- Cookie endpoints: SameSite=Strict and Origin validation (CSRF).
- Deny by default (fallback authorization policy). Permission-based policies, not role-name checks.
- Enforce own/team/all data scope on the server for every record. The actor's user ID comes from the
  token, never from the request. Angular guards are UX only.
- Payroll is maker-checker: the preparer cannot approve the same run.
- PII: encrypt PAN and bank account numbers (key in Key Vault); store only last 4 digits of Aadhaar;
  never log PII, passwords or tokens; mask in UI and exports.
- Secrets: `dotnet user-secrets` locally; Key Vault + managed identity in Azure. Nothing secret in git.
- Audit every create/update/delete/approve and every read of salary or identity data.

## Data rules
- Money: C# `decimal`, SQL `DECIMAL(18,2)`. Never float.
- Timestamps in UTC, shown in IST. Business dates (attendance, leave) are IST `DATE`.
- Financial year: April to March.
- Statutory rates come from effective-dated tables, never from code. A missing rule must fail loudly.

## Definition of done
Builds with no warnings; tests pass (include 401/403 and data-scope tests); validation on client and
server; script re-runs safely; docs updated.
