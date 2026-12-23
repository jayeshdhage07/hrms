# HRMS progress

## Phase 2 · Scaffold implemented, .NET execution blocked

- [Run and test instructions](../README.md) cover the Angular 22 application, dev proxy and [Visual Studio solution](../hrms-backend/Hrms.sln). No business modules, migrations, Azure resources or authentication issuance were added. The three existing SQL scripts have unchanged hashes.
- Added the NgModule-only Material shell, lazy dashboard, environments and typed health client. Angular 22.3.4, Material/CDK 22.3.4, CLI 22.3.2 and TypeScript 6.0.3 are installed locally. No zone.js installation. npm reported zero vulnerabilities and blocked four dependency lifecycle scripts under its default policy. No override was required.
- Added the four production projects, two xUnit projects, controller API, ProblemDetails, development OpenAPI, health check, structured logging, optional Application Insights telemetry and authenticated fallback. The Angular health client and API share the `/api/v1/health` contract.
- NuGet initially blocked vulnerable transitive dependencies. Updated the ASP.NET Core packages to 10.0.16 and pinned Microsoft.Bcl.Cryptography 10.0.16. Restore then succeeded with auditing and warnings as errors enabled.

| Verification | Actual result |
|---|---|
| Angular production build | Exit 0, 356.00 kB initial bundle and a separate 4.96 kB dashboard chunk |
| Angular Vitest | 1 file passed, 4 tests passed |
| Local development proxy | Dashboard shell HTTP 200. A temporary loopback test listener received the unchanged health path and returned HTTP 200. The .NET API was unavailable. |
| .NET 10 Release build | All six projects compiled, 0 warnings and 0 errors. Separate static checks confirmed the four reference boundaries. |
| Visual Studio 2026 | MSBuild 18.7.8 built the solution with exit 0. Windows blocked the Visual Studio command-line launcher, so IDE opening remains unverified. |
| .NET tests | Both Debug and Release failed at discovery. Windows Application Control blocked both test DLLs with 0x800711C7. No .NET tests executed. |
| API startup | Windows blocked Hrms.Api.exe. Live health, OpenAPI, authorization and end-to-end proxy checks remain unverified. |

**Pending verification.** Run the .NET test suite, open the solution in Visual Studio and start the API in an environment approved to execute local builds. Check the live dashboard connection. No application control policy or test was disabled. Record-level scope tests belong with the first data endpoints. Phase 3 has not started.

## Phase 1 · Design awaiting owner decisions

- [PLAN.md](PLAN.md) contains the MVP scope, architecture, logical ERD, API permissions, role matrix, Angular routes and risks.
- Waiting for [six business decisions](PLAN.md#6-decisions-for-the-owner) on pay periods, attendance, leave, salary, workforce and locations, and shifts. The access matrix is proposed. Statutory rules still require professional review.
- The last local database check reached SQL Server Enterprise Evaluation on `localhost`. The documented development target is Developer or Express.
- Phase 1 delivered documentation only. No SQL scripts were applied.
