# HRMS progress

## Hardening Phase D · Final verification and migration 045 rollout

27 December 2026. Applied [045_security_hardening.sql](../hrms-backend/database/045_security_hardening.sql) to `HRMS_Dev` alongside `HRMS_Test`, ran read-only journal checks on both databases, re-scanned the full diff and new files, and attempted loopback API smoke checks. Optional Auth0 integration remains intact.

| Verification | Actual result |
|---|---|
| `HRMS_Dev` migration `045_security_hardening.sql` | `-DryRun` succeeded; committed `1 migration(s) to HRMS_Dev.`; `-VerifyReplay` passed across all 45 migrations (`Transaction rolled back.`); `-CheckJournal` verified 45 versions, filenames and SHA-256 hashes. `app_executor` retains `EXECUTE GRANT` on `auth.usp_Role_SetPermissions`. Query confirmed `0` existing non-`All` rows for `Role.Manage`, `User.Manage`, `Privacy.Manage`, `Org.Read` or `Org.Manage`. |
| `HRMS_Test` journal | `-CheckJournal` verified 45 versions, filenames and SHA-256 hashes (read-only). |
| Security diff and new-file scan | `unsafe_diff_hits=0`, `unsafe_new_hits=0`, `auth0_refs=4` (Auth0 preserved in both environment files, `web.config` and `staticwebapp.config.json`). |
| Loopback `Hrms.Api.dll` smoke check | **Blocked on this host** by Windows Application Control (`0x800711C7`) loading the newly compiled `Hrms.Api.dll`. Temporary output files cleaned up. |
| `actionlint` | Not installed on this host PATH (no GitHub workflow files were modified in Phases A–D). |
| Remaining authorized-runner checks | Run `dotnet test Hrms.sln -c Release`, `npm run build` (production), and live loopback/staging smoke tests on an authorized runner where Windows Application Control permits executing newly compiled binaries. |
| Remaining live-Azure checks | Verify App Service/SWA ingress headers before enabling `TrustedProxies` / `ASPNETCORE_FORWARDEDHEADERS_ENABLED`, and keep statutory/payroll policies gated until adviser approval. |

Proposed commit message (if committing Phases A–D together) — `fix(security): harden scopes, rate limits, headers, upload checks, UI auth and domain enums`

## Hardening Phase C · Strongly-typed enums

27 December 2026. Introduced domain enums across backend and frontend matching the existing SQL `CHECK` constraints and API wire contracts verbatim. No SQL migrations or wire format changes were needed.

- Added [Enums.cs](../hrms-backend/src/Hrms.Domain/Enums.cs) defining 21 domain enums (`DataScope`, `EmploymentType`, `Gender`, `PunchDirection`, `LeaveFrequency`, `LeavePortion`, `RequestStatus`, `SalaryComponentKind`, `PfMode`, `EsiMode`, `TaxRegime`, `TaxDeclarationStatus`, `PayrollState`, `WithdrawalReason`, `ExitStage`, `SettlementStage`, `PrivacyKind`, `PrivacyStage`, `PrivacyRecordGroup`, `RegisterKind`, `ReportKind`) plus strict ordinal `DomainEnum.IsDefined<TEnum>(string?)` (rejecting numeric strings, casing drift and whitespace).
- Replaced raw validation literals with `DomainEnum.IsDefined` / `nameof(...)` in `Access.cs`, `Workforce.cs`, `Requests.cs`, `Listing.cs`, `Employees.cs`, `Payroll/Contracts.cs`, `Time/TimeRules.cs`, `PrivacyController.cs` and `PayrollController.cs`.
- Added [EnumTests.cs](../hrms-backend/tests/Hrms.UnitTests/EnumTests.cs) verifying exact enum names against SQL contracts and strict rejection of numeric, cased, whitespace and unknown inputs.
- Added [enums.ts](../hrms-front-end/src/app/shared/enums.ts) mirroring the same literal arrays and union types, wired into `auth.service.ts`, `access.component.ts` and `exits.service.ts`.

| Verification | Actual result |
|---|---|
| .NET Release build | `Build succeeded.` `0 Warning(s)`, `0 Error(s)` (7.14s). |
| .NET tests (`Hrms.UnitTests`, `Hrms.IntegrationTests`) | Still blocked on this host by Windows Application Control (`0x800711C7`) per Phase A. Must run on an authorized runner. |
| TypeScript strict checks | `tsc -p tsconfig.app.json --noEmit` exit 0; `tsc -p tsconfig.spec.json --noEmit` exit 0. |
| Angular Vitest | `Test Files  7 passed (7)`, `Tests  48 passed (48)` (exit 0, 3.89s). |
| Angular production build | Still blocked on this host by Windows Application Control on `@rolldown/binding-win32-x64-msvc` per Phase B. Must run on an authorized runner. |

Proposed commit message — `refactor(domain): add strict domain enums and matching Angular types`

## Hardening Phase B · Front-end hardening and cleanup

27 December 2026. Applied front-end hardening and dead-code cleanup while keeping optional Auth0 integration and demo-compatible statutory formats intact.

- Updated [access.component.ts](../hrms-front-end/src/app/features/access/access.component.ts) so `Privacy.Manage`, `Org.Read` and `Org.Manage` only expose `All`-scope toggles (matching backend and SQL `045_security_hardening.sql`).
- Updated [auth.interceptor.ts](../hrms-front-end/src/app/core/auth/auth.interceptor.ts) and [auth.service.ts](../hrms-front-end/src/app/core/auth/auth.service.ts) so `X-Hrms-Reauthenticate` performs a single navigation to `/auth/login?reauth=1` via `auth.end('/auth/login?reauth=1')`.
- Wrapped `sessionStorage` access in `auth.service.ts` in `try/catch` helpers so restricted storage environments do not break sign-in or logout.
- Removed the dead password-only `if ('accessToken' in session)` branch in `auth.service.ts` (`login()` now returns `Observable<Challenge>`) and updated all six affected Angular unit specs (`app.component.spec.ts`, `workforce.spec.ts`, `exits.spec.ts`, `payroll.spec.ts`, `time.spec.ts`, `auth.spec.ts`) to the real two-step `login` → `verify` flow.
- Added Angular unit tests in `auth.spec.ts` verifying single reauth navigation and `All`-only role toggles for `Privacy.Manage`, `Org.Read` and `Org.Manage`.
- Guarded bootstrap error console output in [main.ts](../hrms-front-end/src/main.ts) behind `isDevMode()`.
- Fixed settlement confirmation wording per action (`approve`, `publish`, `withdraw`), trimmed clearance task/remarks input, and added client-side owner/responsibility checks in [exits.component.html](../hrms-front-end/src/app/features/exits/exits.component.html) and [exits.component.ts](../hrms-front-end/src/app/features/exits/exits.component.ts).
- Updated [launch.json](../hrms-front-end/.vscode/launch.json) launch URL from `http://localhost:4200/` to `https://localhost:4200/`.

| Verification | Actual result |
|---|---|
| TypeScript strict checks | `tsc -p tsconfig.app.json --noEmit` exit 0; `tsc -p tsconfig.spec.json --noEmit` exit 0. |
| Angular Vitest | `Test Files  7 passed (7)`, `Tests  48 passed (48)` (exit 0). |
| Angular development build | `Application bundle generation complete. [2.852 seconds]` (exit 0). |
| Angular production build (`npm run build`) | **Blocked on this host** at chunk optimization: Windows Application Control blocked `node_modules/@rolldown/binding-win32-x64-msvc/rolldown-binding.win32-x64-msvc.node` (`ERR_DLOPEN_FAILED`). No policy or `node_modules` package was changed. Must run on an authorized runner. |

Proposed commit message — `fix(web): harden auth storage and console output, align all-only role toggles and clean dead login branch`

## Hardening Phase A · Backend, DB and infra security fixes

27 December 2026. Applied targeted hardening fixes from the full-stack security audit without changing API contracts, role workflows, Auth0 integration, or demo statutory formats. `HRMS_Dev` was not modified.

- Added [045_security_hardening.sql](../hrms-backend/database/045_security_hardening.sql) updating `auth.usp_Role_SetPermissions` so `Privacy.Manage`, `Org.Read` and `Org.Manage` require `DataScope = 'All'` (matching runtime enforcement in `SecurityServices.cs`, `Workforce.cs` and `auth.service.ts`), and mirrored the same invariant in `GrantValidator`.
- Extended API rate limiting in `SecurityServices.cs`, `Program.cs` and controllers: moved `UseRateLimiter()` after `UseAuthentication()` (keeping `RequestSecurity` ahead of both), kept `"auth"` per `(IP, action)`, added `"ready"` (20/min IP), `"upload"` (10/min user), `"export"` (20/min user), `"privacy"` (20/min user), global limits (300/min authenticated user, 120/min anonymous IP; `/api/v1/health` exempt), and `Retry-After: 60` on `429`. Note: proxy IP forwarding (`TrustedProxies` / `ASPNETCORE_FORWARDEDHEADERS_ENABLED`) remains disabled until App Service ingress headers are verified.
- Switched `RecentAuthenticationAttribute` to `TimeProvider`, removed duplicate `Cache-Control` assignment from `RequestSecurity.cs`, and added user-friendly `50409` mappings for `"Invalid or stale privacy decision."`, `"Missing policy."` and `"Recovery setup failed."`.
- Tightened Aadhaar digit-boundary matching in `AzureFileInspector.cs` (`(?<!\d)\d{4}[ -]?\d{4}[ -]?\d{4}(?!\d)`) and `infra/scripts/inspect.sh` (`(^|[^0-9])([0-9][[:space:]-]*){11}[0-9]([^0-9]|$)`) to match Windows inspection behavior and reduce false positives while keeping Aadhaar rejection active.
- Added `Cache-Control: no-store` and `Strict-Transport-Security: max-age=31536000` to [web.config](../hrms-front-end/public/web.config), and removed `;localhost` from production `AllowedHosts` in [main.bicep](../infra/main.bicep).
- Added Phase A unit and integration test coverage in `AuthorizationTests.cs`, `AssuranceTests.cs` and `CloudTests.cs`.

| Verification | Actual result |
|---|---|
| .NET Release build | `Build succeeded.` `0 Warning(s)`, `0 Error(s)`. |
| .NET tests (`Hrms.UnitTests`, `Hrms.IntegrationTests`) | **Blocked on this host** by Windows Application Control policy (`0x800711C7`) loading the newly compiled test assemblies. No policy or test was bypassed. Must run on an authorized runner. |
| SQL `HRMS_Test` | Dry run succeeded; committed `045_security_hardening.sql`; `-VerifyReplay` passed across all 45 migrations; `-CheckJournal` verified 45 versions, filenames and SHA-256 hashes; `database_verification.sql` passed all 21 checks (`PASS rollback verified`); rolled-back scope test rejected all 6 narrower scopes with `50409` and accepted `All`. **`HRMS_Dev` not migrated yet.** |
| `infra/scripts/inspect.sh` | Git Bash `bash -n` exited 0; 10/10 synthetic regex boundary cases matched expected return codes. |
| Infrastructure | `az bicep build` and `az bicep build-params` (dev and prod with dummy inputs) each exited 0; `python infra/tests/test_release.py` passed (`Ran 7 tests in 0.038s`, `OK`). |

Proposed commit message — `fix(security): enforce all-only scopes, add API rate limits, harden headers and align upload checks`

## Phase 9F · Release security and validation fixes

24 December 2026. Repository changes address all eight Phase 9E review findings. Live environment setup and deployment are still on hold. See the [release runbook](AZURE.md#isolate-identities-environments-and-runners) and [SQL edition guide](DATABASE.md#switch-an-existing-sql-server-2025-evaluation-instance-to-enterprise-developer).

| Finding | Change and evidence |
|---|---|
| H01 | Split preview, apply, SQL and release jobs into separate environments and runner labels per stage. Each uses its own client setting. Exact-environment human review is mandatory for production and both apply jobs. The corresponding GitHub and Entra resources still need separate configuration. |
| H02 | The Linux package job now has 16 cases covering readable output, rejection, synthetic identifiers, masked identifiers and OCR unavailability. Five local Bash checks with simulated OCR output returned the expected status codes. Actual Ubuntu OCR remains unverified. |
| H03 | Both API test hosts use isolated SQL and mail configuration with ephemeral protection keys and no scheduled reset or exit workers. Tests reject unsafe database targets. The Windows workflow also directs the application connection to HRMS_Test. |
| M01 | Drain both document worker streams concurrently into a discard sink. Process tests exercised 1 MiB per stream, preservation of the exit code and timeout cancellation. |
| M02 | Replace the mutable publisher image with an explicit Microsoft Container Registry manifest digest. Verified the manifest by digest and the Linux amd64 metadata. Docker publication remains untested. |
| M03 | Check the diagnostic OIDC token against the job, repository, commit, environment and exact configured subject before login. Tests cover both legacy and immutable formats. The real GitHub subject remains unconfirmed. |
| M04 | An apply run now requires an independent review after preview and a matching fingerprint covering the run, target, commit, compiled inputs and resource changes. Missing authorization or drift fails the run. Offline tests use synthetic provider responses. |
| L01 | The new read-only `-CheckJournal` mode verified all 44 versions, filenames and SHA-256 values on both local databases. Temporary file copies with missing, altered, renamed and pending scripts were each rejected. No migration, SQL backup or edition change ran. |

| Local verification | Actual result |
|---|---|
| .NET Release | `Build succeeded.` 0 warnings, 0 errors. Unit tests 44 passed. Integration tests 75 passed. Both suites reported zero failed and zero skipped. |
| Angular | Production initial bundle 464.75 kB. `Test Files 7 passed (7)` and `Tests 46 passed (46)`. |
| Loopback API | OpenAPI timed out once at four seconds. With a 30-second limit it returned 200 in 3.913 seconds. All seven health, OpenAPI, privacy, authorization and refresh-origin checks passed on retry. The temporary API stopped. |
| Deployment tooling | Seven offline tests passed. Actionlint and Bicep template and both parameter builds exited 0. All four Bash scripts parsed. Embedded Python parsed. Simulated staging and public smoke checks passed. |

No repository push, hosted workflow, Azure sign-in, what-if, provisioning or deployment was performed. Native Linux fixtures, live federation and environment protections, deployment and recovery still require separate verification.

Proposed commit message — `fix(release): isolate deployment identities and test hosts, bind approvals and validate uploads and migration history`

## Phase 9E · Pre-deployment stabilization

24 December 2026. The local Windows execution block recorded below cleared. Windows reported Smart App Control off and Defender real-time protection on. No policy was changed during this check. The original .NET test projects ran without skips or changes to test discovery.

Confirmed the remote default branch is `master`. Aligned the three workflows, the Azure login guard and the Static Web Apps production branch with it. Verified seven upstream release tags and pinned all 11 external action references to their full commit IDs, resolving the annotated Azure login tag to its underlying commit. Manual dispatch, opt-in Azure gates and independent production approval remain in place.

| Check | Observed result |
|---|---|
| Release build | Solution and demo seeder each reported `Build succeeded.`, 0 warnings and 0 errors. Framework-dependent API publish exited 0. Seeder was only compiled. |
| .NET unit | `Passed!  - Failed: 0, Passed: 44, Skipped: 0, Total: 44` |
| .NET integration | `Passed!  - Failed: 0, Passed: 68, Skipped: 0, Total: 68` with rollback fixtures on HRMS_Test, including six scan-verdict cases. |
| API loopback | Health, OpenAPI and privacy notice returned 200. Protected version and privacy queue returned 401. Cookie-less refresh returned 403 for an untrusted origin and 401 for the configured origin. All seven responses had CSP and no-store. The temporary process stopped. |
| Angular | Production initial bundle 464.75 kB. Static Web Apps configuration matched the source. `Test Files 7 passed (7)` and `Tests 46 passed (46)`. |
| Infrastructure | Bicep template and both parameter files compiled locally with dummy inputs. Actionlint exited 0. Three Bash syntax checks, Python fixture parsing and simulated staging and public smoke checks passed. |
| SQL Server | Local standalone Enterprise Evaluation 17.0.1000.7. Both HRMS_Dev and HRMS_Test were online with compatibility 170, snapshot reads enabled and 44 journal entries through 044. |

The owner requested [edition upgrade instructions](DATABASE.md#switch-an-existing-sql-server-2025-evaluation-instance-to-enterprise-developer) only. The read-only checks in that guide were tested. No SQL edition upgrade, backup or migration was run.

The [Linux inspector check](AZURE.md#validate-the-linux-inspector-without-azure) now validates rebuilt pixels and explicit rejection codes. Native Ubuntu execution is pending. No Azure resources were created. Live cloud verification and a restore drill still require approval.

Proposed commit message — `ci: align HRMS releases with master, pin actions and verify Linux upload fixtures`

## Phases 10A–10C · Local Azure preparation

24 December 2026. See the [deployment and recovery runbook](AZURE.md). No Azure deployment, resource creation, GitHub run, production SQL, account creation or live mail send occurred. Approval for cloud operations remains outstanding.

- 10A adds the resource-group Bicep template, dev and prod parameters, Central India services, global static frontend with linked API, runtime identities, scoped access, network controls, budgets, backups and prod staging.
- 10B adds Linux upload inspection, dedicated Defender quarantine, encrypted Blob storage, shared wrapped Data Protection keys, managed-identity mail and monitoring, readiness and a separate one-time operator bootstrap. Local Windows providers remain available.
- 10C adds protected manual workflows with OIDC, a migration runner supporting Entra access tokens, scoped SQL grants, slot checks, linked-site smoke tests and recovery procedures. Azure jobs default to disabled. Workflows currently use release tags. Verify immutable action SHAs before enabling elevated deployments.

| Local verification | Observed result |
|---|---|
| Bicep 0.50.24 | Main template and dev/prod parameter compilation each exited 0 using dummy inputs. No Azure preview or provider validation. |
| actionlint 1.7.12, PowerShell and Bash | actionlint exit 0. Both PowerShell files parsed with zero errors. All three Bash scripts passed syntax checks. Staging and public smoke logic passed with simulated responses only. |
| SQL | Local HRMS_Test dry run skipped all 44 journalled scripts. `Verification succeeded. Transaction rolled back.` Mismatched Azure database names were rejected offline. |
| Angular | Production initial total 464.75 kB. `Test Files 7 passed (7)` and `Tests 46 passed (46)`. The SWA configuration is present in the browser build. |
| .NET | Release build succeeded with 0 warnings, 0 errors. Local framework-dependent API publish passed. |
| Release blocker | Windows Code Integrity event 3077, policy VerifiedAndReputableDesktop, error 0x800711C7. Unit summary 4 passed, 40 failed, 0 skipped. Integration assembly blocked at discovery. New scan tests remain unexecuted. No policies or tests were disabled. |

Still required before release are passing .NET tests on an authorized runner, Linux worker fixture execution, approvals and dev cloud verification of identities, migrations, mail, uploads, linked cookies, telemetry and recovery. No live service behavior is inferred from template compilation.

Proposed commit message — `feat(azure): prepare HRMS infrastructure, managed services and gated releases`

## Phase 9 follow-up · Optional Auth0 profile

24 December 2026. Integrated `@auth0/auth0-angular` 2.18.0 in the lazy authentication NgModule. Login, signup, root callback handling, profile display and Auth0 logout use the official SDK. The development and production browser policies permit the configured tenant for HTTPS connections and frames. Auth0 identities receive no HRMS token or employee permissions. Existing HRMS MFA and the protected dashboard remain independent. No backend, database or Azure changes.

| Check | Result |
|---|---|
| Angular | Development and production builds completed. Production initial total 464.75 kB. Vitest reported `Test Files 7 passed (7)` and `Tests 46 passed (46)`. |
| Dependencies | `npm audit` reported `found 0 vulnerabilities`. npm kept its install-script restrictions in place. |
| Browser and tenant | Headless Chrome loaded the built Angular files through a test harness at the registered origin. Both login and signup used the intended client, tenant, HTTPS redirect and PKCE. On recheck after enabling the connection, both requests redirected with HTTP 302 and reached Universal Login with HTTP 200. The signup request carried the signup hint. The regular HRMS login remained available. |
| Pending | The successful callback, profile, logout and denial of HRMS access were tested using the Angular SDK with a simulated network client. Live sign-in, signup, renewal and logout remain unverified. No credentials were entered or users created. See [setup](../README.md#optional-auth0-profile) and [browser checklist](UI-TEST-CHECKLIST.md#optional-auth0-profile). |

Proposed commit message — `feat(auth): add optional Auth0 Universal Login and profile alongside HRMS MFA`

## Phase 9 follow-up · Android authenticator enrollment

24 December 2026. The first-login screen now generates a Google Authenticator QR code locally, labels it with HRMS and the account email, hides manual entry by default and counts down the five-minute challenge. Restart, expiry and verification clear setup information. Existing enrollments keep their current factors. No API, SQL or Azure changes.

- Production build completed without warnings. Initial total 462.14 kB. The QR browser chunk is loaded on demand (24.67 kB raw, 8.31 kB estimated transfer). Angular explicitly allows the CommonJS packages `qrcode` and its helper `dijkstrajs` for this chunk. npm kept its install-script restrictions in place. `npm audit` reported `found 0 vulnerabilities`.
- Vitest reported `Test Files 6 passed (6)` and `Tests 40 passed (40)`. Tests compare the rendered QR with the expected enrollment URI and cover manual entry, restart, expiry, returning users and verification.
- Headless Chrome rendered the production bundle with synthetic API responses at viewport widths of 1262 and 504 pixels. Both showed a 244-pixel local image without horizontal overflow. Manual reveal and cleanup after verification passed. A [physical Android scan](UI-TEST-CHECKLIST.md#phase-9-security-and-privacy) remains unverified. Standard TOTP does not restrict enrollment to an operating system.

Proposed commit message — `feat(auth): add local QR enrollment for Google Authenticator on Android`

## Phase 9A–9D · Security and privacy remediation

24 December 2026. [Remediation register with locations](SECURITY-REVIEW.md) · [Privacy operations](PRIVACY.md) · [Sign-in instructions](../README.md#sign-in-after-the-phase-9-upgrade)

- **9A** added authenticator enrollment, single-use recovery codes, a recent-login check, absolute session expiry, local password screening, browser headers, host and proxy restrictions and logout recovery. Existing sessions must sign in again.
- **9B** protected payroll history, scoped manager details, restricted procedure access, removed free-text audit reasons and rebuilt new files from reviewed pixels. New PDF copies lose digital signatures and selectable text.
- **9C** added personal privacy requests, an officer queue, holds, notice and optional consent records, an incident runbook, protected mail retries and the matching Azure SQL extension.
- **9D** bounded exports, streamed report CSVs and tuned attendance, payroll and audit queries. All twelve before-and-after attendance comparisons matched after separating SQL informational warnings from rows.

| Check | Actual output or observation |
|---|---|
| Release solution and demo seeder | Both reported `Build succeeded.` with `0 Warning(s)` and `0 Error(s)`. |
| .NET unit tests | `Passed!  - Failed: 0, Passed: 44, Skipped: 0, Total: 44` |
| .NET integration tests | `Passed!  - Failed: 0, Passed: 62, Skipped: 0, Total: 62` on HRMS_Test, including Windows document inspection. Earlier Windows Application Control failures cleared on retry without a policy change. |
| Angular | Production build initial total 461.76 kB. Vitest reported `Test Files  6 passed (6)` and `Tests  37 passed (37)`. |
| Dependency checks | npm reported `found 0 vulnerabilities`. NuGet reported no vulnerable packages for the six solution projects and demo seeder, including transitive packages. |
| Database | Applied through 044 on HRMS_Test and HRMS_Dev. Replay on each reported `Verification succeeded. Transaction rolled back.` Development rerun reported `Committed 0 migration(s) to HRMS_Dev.` SQL verification on HRMS_Test reported `PASS rollback verified`. |
| Development counts | 5 roles, 48 permissions, 12 statutory rates. 55 employees, 75 documents, 5 runs, 95 published payslips, 10 exits and 3 settlements. Payroll and gratuity policy verification counts remain zero in demo data. |
| API smoke | Temporary loopback host returned 200 for health, OpenAPI and public privacy notice, 401 for privacy queue and protected version. All five responses had CSP and no-store headers. The temporary host was stopped. |

**Release decisions still outstanding.** Approve the privacy contact, notice, response target, retention schedule, incident ownership and account recovery arrangements. Configure deployment secrets, the offline password list, host settings and protected persistent storage. Real browser interactions, SMTP delivery, Entra authentication, production load and deployment policies were outside the automated run. No records were purged. Production payroll remains subject to separate statutory approval.

Proposed commit message — `feat(security): enforce MFA, protect HR records, add privacy workflows and bound reporting`

## Phase 8.1 · Local payroll and exit demo

Seeded localhost `HRMS_Dev` on 24 December 2026. See [accounts and fixtures](DEMO-DATA.md#payroll-and-exits) and the [UI checklist](UI-TEST-CHECKLIST.md#phase-81-payroll-and-exit-demo). The new `payroll02` account is linked to EMP013. The original `payroll` prepares runs. Windows DPAPI protects the new credential separately. No new grants or migrations were required.

| Check | Observed result |
|---|---|
| Preview | Rolled back all demo changes. Confirmed 50 employees, zero runs, exits, period locks and new checker accounts. A second preview verified the outstanding declaration review and all remaining November locks before rollback. |
| Committed payroll | 55 assignments, six components, six bands, 55 verified declarations and one submitted. 4,728 imported punches. June run 48 and November run 49 locked with 95 payslips. November runs 50, 51 and 52 approved, calculated and draft respectively. IDs are local to this import. |
| Exits | 10 requests, 35 clearance items, three pending tasks, three settlements. Five historical leavers and 50 current employees. December attendance remains open. |
| Application and data checks | 11 successful demo sign-ins, 10 employee payslip PDFs, one settlement PDF, bank advice, four statutory registers, two tax exports, five dashboard checks and four report CSVs. Positive PF, ESI, PT, LWF and TDS deductions present. |
| Rerun | `Already seeded. Skipped all writes, credentials and sign-ins.` Counts matched. Both payroll credential files readable by the Windows profile. |
| .NET Release | Seeder and solution each reported `Build succeeded.` with 0 warnings and 0 errors. 44 unit and 53 integration tests passed, 0 failed, 0 skipped. |
| Angular | Production build initial total 460.12 kB. Vitest reported `Test Files  6 passed (6)` and `Tests  34 passed (34)`. |

Created and migrated local `HRMS_Test` through 040. Integration tests now default to it because the payroll fixtures need to create shifts and claim months already locked in the development demo. The application still uses `HRMS_Dev`. An explicit `HRMS_TEST_SQL` overrides the test default.

Checks used the application services, SQL and automated tests. No signed-in browser walkthrough or visual PDF inspection was performed. The provisional payroll and gratuity settings are for synthetic development trials only.

## Phase 8 · Exits, dashboards, reports and audit

- Implemented scoped resignations, configurable calendar notice, HR decisions, assigned clearance, dated employment end, session expiry, settlement calculation, independent approval and locking, leave ledger debit, publication, PDF and receipt-based exit closure. Added [operations and trial instructions](EXITS-AND-REPORTS.md).
- Added dashboard metrics and charts based on live permissions, headcount, attrition, attendance and locked payroll reports, filtered CSV downloads and a read-only audit viewer with IST date filters. New reports and existing payroll CSV files use the shared spreadsheet-safe text formatter.
- Deployed 035–040 to localhost HRMS_Dev with Windows authentication. The pending dry run succeeded. Deployment reported `Committed 6 migration(s) to HRMS_Dev.` Replay reported `Verification succeeded. Transaction rolled back.` The normal rerun reported `Committed 0 migration(s) to HRMS_Dev.`

| Verification | Observed output |
|---|---|
| .NET Release | Build succeeded. 0 warnings, 0 errors |
| Unit tests | 44 passed, 0 failed, 0 skipped |
| SQL-backed integration tests | 53 passed, 0 failed, 0 skipped |
| Angular production | Initial 460.12 kB, estimated transfer 111.73 kB. Separate lazy exits, reports, audit and dashboard modules |
| Angular Vitest | 6 files passed, 34 tests passed |
| SQL verification | 21 checks passed including rollback. 5 roles, 47 permissions, 92 grants, 96 scopes, 12 statutory rates and 40 migrations |
| Post-test demo check | 50 employees, 11 active accounts, 0 exits, 0 clearance items, 0 settlements, 0 claimed months, 0 verified gratuity rules |

The tests exercised the API in process with SQL rollback fixtures and Angular with simulated HTTP. They covered recovery limits, rounding, the eligibility boundary, exit cutoff, checklist blocking, self-approval denial, repeated lock rejection, statement generation, report scopes, CSV injection and audit filtering. No signed-in browser walkthrough, PDF visual inspection, scheduled midnight observation, payment or filing was performed.

The trial needs separate payroll preparer and checker accounts. HR must select the eligible earned leave type and divisor. The development gratuity fixture is unverified. Production requires adviser review of the actual service, classification and rates. Payroll records verified wage bases, tax withheld and payments already made. Deliver statements through an authorised channel after account expiry.

## Phase 7 · Maharashtra payroll

Implemented the [approved calculation baseline](PAYROLL-CALCULATION-SPEC.md) for the ten example profiles. See the [payroll guide](PAYROLL.md) for setup, API permissions, coverage and production limits.

- Added salary components and percentage structures, effective employee assignments, employee tax submissions, evidence review, calendar proration, attendance reconciliation, wage add-back, contributions, arrears and annual tax projection.
- Added Draft → Calculated → Approved → Locked, version checks, maker history, independent approval, withdrawal before lock, immutable results, publication, scoped PDF download and masked CSV reconciliation. The four scheme registers and Form 138 and Form 130 preparation extracts use locked results. A deposit records one reconciled challan allocation per run.
- Applied 028–034 on localhost HRMS_Dev. Final replay reported `Verification succeeded. Transaction rolled back.` A normal rerun reported `Committed 0 migration(s) to HRMS_Dev.`

| Verification | Observed result |
|---|---|
| .NET Release build | Build succeeded. 0 warnings, 0 errors |
| xUnit | 37 unit tests passed, including P01–P10. 47 SQL-backed integration tests passed. Zero skipped |
| Angular production build | 458.26 kB initial, estimated transfer 111.47 kB. Separate lazy payroll and payslip modules |
| Angular Vitest | 5 files passed, 29 tests passed |
| Read-only post-test check | 34 migrations, 12 statutory rates and 50 employees. Zero verified policies, salary assignments, declarations, payroll runs, released payslips or claimed months |

The API tests used in-process HTTP and rollback transactions, including repeated calculation, stale inputs, independent checking, locked edits, arrears, exports and cross-employee PDF denial. Angular tests used simulated HTTP. No signed-in manual walkthrough, visual PDF inspection, payment or filing was performed.

At the end of Phase 7 one linked demo PayrollAdmin existed. Phase 8.1 added the second checker and salary examples. Production requires adviser review and a verified policy. The seeded policy remains development-only.

## Phase 6 · Attendance, holidays and leave

- Added [setup and testing instructions](ATTENDANCE-LEAVE.md) and extended the [UI checklist](UI-TEST-CHECKLIST.md). Reused the existing organisation tables and forward-only migration runner. Added permission-scoped attendance, holiday and leave controllers, validated Dapper contracts, lazy Angular NgModules and typed services.
- Added scheduled workdays, weekly offs, location calendars, web punches, mapped CSV preview and import, correction approvals, effective leave policies, manual and periodic credits, reservations, reversals, approval queues and a team calendar. Added a period snapshot and payroll claim procedure. Payroll processing remains a future phase.
- Applied 018–026 and the follow-up 027 calendar navigation migration to localhost HRMS_Dev. Both dry runs succeeded. Final replay reported `Verification succeeded. Transaction rolled back.` The next deployment reported `Committed 0 migration(s) to HRMS_Dev.`
- Loaded the opt-in December 2026 examples once. The second run reported `Time demo already loaded. No changes.` Final totals after automated tests were 27 migrations, 11 accounts, 32 permissions, 50 employees, 3 configured shifts, 5 calendars, 5 holidays, 99 punches, 1 correction, 5 leave types, 25 location policies, 202 ledger entries and 5 leave requests. No period lock or snapshot remains. The 12 existing statutory rates are unchanged.

| Final verification | Observed output |
|---|---|
| .NET Release | Build succeeded. 0 warnings, 0 errors |
| xUnit | Unit tests passed 22/22. SQL-backed integration tests passed 40/40. No skipped tests |
| Angular production | Initial 448.86 kB, estimated transfer 108.82 kB. Separate lazy attendance, leave and holiday modules |
| Angular Vitest | 4 files passed, 25 tests passed |

Tests covered overlapping halves, sandwich on and off across a month boundary, negative limits, duplicate accruals, cancellation reversals, location holidays, overnight CSV imports, web punches, regularisation, approval boundaries, 401/403, calendar scope, lock and unlock, and payroll claim protection. API tests ran in-process using SQL rollback transactions. Browser tests used Angular's simulated HTTP backend. No manual signed-in browser walkthrough or physical device export was verified.

Demo balances are fictional. Actual entitlements, policies and official holiday dates require owner approval. CSV batches accept up to 100 data rows. HR initiates posting in chronological order. Sandwich charging covers intervening days within one request. No new software or cloud resources were installed.

## Phase 5.1 · Local demo workforce

- Added an opt-in [demo runner](../hrms-backend/database/demo/Seed-DemoData.ps1), [account guide](DEMO-DATA.md) and [UI checklist](UI-TEST-CHECKLIST.md). Imported the synthetic workforce on localhost into HRMS_Dev. The second run reported `Already seeded. Skipped all writes, including credentials and files.` One completion marker remains.
- Verified 1 company, 5 locations with 10 employees each, 10 departments, 20 designations, 5 grades, 3 example shifts and 50 shift assignments. The 50 employees have 80 history entries, 50 bank records, 50 statutory records and 75 available PDFs. EMP050 has no reports or linked login.
- Verified 10 demo logins and their exact employee sets through the application. HR and payroll each saw 50, the three managers saw 10, 8 and 10 respectively, and each employee saw one. The original active SuperAdmin remains. Final totals are 11 accounts, 11 role links, 5 roles, 25 permissions, 52 scopes, 17 migrations and 12 provisional statutory rates.

| Verification | Actual result |
|---|---|
| File and identifier checks | 75 PDFs passed Defender and OCR, 75 decrypted downloads matched their originals, 50 sets of bank and statutory details returned expected masked values |
| Running local API | HTTP 200 for health, logins in all four demo roles and PDF download. HR search for EMP011 returned 1 employee, 2 history rows, 2 documents and masked bank and statutory data. All four logouts returned HTTP 204 |
| .NET Release | Solution and separate demo tool builds succeeded, 0 warnings and 0 errors each. Unit tests passed 17/17 and integration tests passed 27/27 against the populated database |
| Angular | Production build succeeded, 445.54 kB initial, 108.30 kB estimated transfer. Vitest passed 18/18 across 3 files |

Verified the live API and automated suites. The signed-in browser checklist remains for hands-on testing. No seeded record was retired during verification. Phase 6 has not started.

## Phase 5 · Organisation, employee records and documents

- Added the [reference implementation guide](VERTICAL-SLICE.md), including feature contracts, permission checks, server paging, encryption, rollback tests and the pattern for future modules. Organisation, employees and documents are lazy Angular NgModules. API controllers use the authenticated actor and Dapper procedures. Master deactivation, soft deletion, effective-dated assignments, manager validation and audit behavior reuse existing contracts.
- Applied 014–017 to local HRMS_Dev using Windows authentication. The dry run rolled back, the deployment committed four scripts, all 17 replayed under rollback and a final normal run committed zero. The 21 existing SQL checks passed. Counts remain 5 roles, 25 permissions, 51 role grants, 52 scopes and 12 provisional statutory rates. No historical migrations were edited.
- Added AES-256-GCM protection for bank accounts, PAN, UAN, ESI and files. Initialized a versioned local development key in API user-secrets. Checked that both the key and mail settings were present without printing them. Preserve the original key and keep backups of the database and private document store together. The production provider uses managed identity and Azure Key Vault. No Azure resources were created.
- Verified the actual Windows Defender and Windows OCR path with synthetic PNG, JPEG and PDF uploads. Fixed PDF rendering overload selection and missing-row handling during verification. A non-released document returned 404 on the final test. Retired metadata and files are retained. Content checks are best-effort and require manual redaction before upload.

| Final verification | Result |
|---|---|
| .NET Release build | Build succeeded. 0 warnings, 0 errors |
| .NET unit tests | Passed 17, failed 0, skipped 0 |
| .NET integration tests | Passed 27, failed 0, skipped 0 |
| Angular production build | Exit 0. 445.54 kB initial bundle, 108.30 kB estimated transfer. Separate lazy organisation, employee and document chunks |
| Angular Vitest | 3 files passed, 18 tests passed |
| SQL after tests | 17 ledger versions, 1 account and 0 locations, departments, designations, employees, documents, bank rows, statutory details and history rows |

Coverage includes Unicode masters, search, sorting, page totals, history, duplicate and stale updates, 401/403/404, Own, Team and All, manager access to protected data, masking, tamper detection, restricted document versions, download and retirement. API integration used SQL Server and rollback fixtures. Angular tests used a simulated HTTP backend. A signed-in manual browser walkthrough and live Key Vault access were not exercised. Azure Blob storage remains deferred.

The owner confirmed Gmail delivery, password reset and successful login after Phase 4. No account permissions were changed in Phase 5. For first use follow [the setup steps](../README.md) with a separate HRAdmin account.

## Phase 4 · Authentication and role-based authorization

- Applied [011](../hrms-backend/database/011_auth_accounts.sql), [012](../hrms-backend/database/012_auth_procedures.sql) and [013](../hrms-backend/database/013_access_management.sql) to localhost HRMS_Dev. Confirmed the reset table, the SuperAdmin User.Manage and Role.Manage All grants and the management procedures. Migration 001–010 files remain unchanged.
- Added API login, password hashing, lockout and per-action throttling, JWTs, live session and permission checks, strict refresh cookies with Origin validation, rotation, reuse revocation, logout, password change and reset, SMTP behind an interface, and user and role management. Pinned the patched Microsoft.Bcl.Cryptography 10.0.16 in Infrastructure after the transitive 10.0.15 dependency failed NuGet audit.
- Added lazy Angular auth and access NgModules, in-memory state, single-flight refresh, protected routes, permission-filtered menu, 403 view, account and scoped role editors, and HTTPS development serving.

| Verification | Actual result |
|---|---|
| Local SQL | Dry run rolled back, three migrations committed, all 13 replayed under rollback, normal rerun applied zero. All 21 existing SQL checks passed. 5 roles, 25 permissions, 51 grants, 52 scopes and 12 statutory rates. |
| Release .NET | Build passed with 0 warnings and 0 errors. 12 unit and 17 integration tests passed, 0 skipped. |
| Authentication | SQL-backed tests covered wrong password, five-attempt lockout, expired JWT, expired refresh and reset tokens, reuse of both token types, Origin checks, logout, password changes, bootstrap refusal, account deactivation, self-assignment denial, cross-user access, 401, 403 and 429. |
| Angular | Production build passed with 381.03 kB initial bundle. 11 tests passed, including guards, menu filtering, reset fragment, session loss, late and concurrent 401 responses. |
| Live HTTPS proxy | Login page and health returned 200. Missing cookie and anonymous users request returned 401. Foreign Origin returned 403. Temporary servers stopped. |

The [first-administrator helper](../hrms-backend/Initialize-Administrator.ps1) passed syntax and a simulated CLI handoff and cleanup check. The real bootstrap service was tested in SQL rollback transactions. No real account was created. The test sender captured reset messages. SMTP delivery and a real browser sign-in with owner credentials remain unverified. Follow [local setup](../README.md) before first use. Development uses a temporary signing key unless configured. Review password length, rate limits and email delivery settings before production.

## Phase 3 · Local database applied and verified

- Created `HRMS_Dev` on `localhost` using Windows authentication, enabled READ_COMMITTED_SNAPSHOT
  and verified that the new database was empty before deployment. The engine reported
  SQL Server 2025 Enterprise Evaluation 17.0.1000.7. Developer or Express remains the ongoing target.
- Reviewed 001–003 before execution. SQL Server 2025 ScriptDom reported no syntax errors.
  The original files are unchanged. Migrations 004–010 address audit metadata, missing indexes,
  validation, explicit own/team/all grants, employee and organisation procedures, login and
  refresh audit, and execute-only access. See [database instructions](DATABASE.md).
- [Run-Database.ps1](../hrms-backend/database/Run-Database.ps1) applied three baseline files
  and seven additional files. The local runner uses Windows shared memory. The local
  network certificate chain was untrusted. No certificate settings were changed.

| Verification | Roles | Permissions | Role grants | Statutory rates | Journal versions |
|---|---:|---:|---:|---:|---:|
| 001–003 applied | 5 | 10 | 15 | 12 | 3 |
| 001–003 replay | 5 | 10 | 15 | 12 | 3 |
| 001–010 applied | 5 | 24 | 50 | 12 | 10 |
| 001–010 replay and normal rerun | 5 | 24 | 50 | 12 | 10 |

- Both verification runs executed the actual SQL again, checked counts and final module
  definitions, then rolled back. The final normal run skipped all ten files. A changed
  temporary copy of 003 was rejected. A deliberately failing dry run left no probe table
  and no extra journal entry.
- Final inventory was 26 tables, 68 stored procedures, two scope functions and 51 scope
  assignments. Seeded rates remain provisional (7 PT, 2 LWF, 2 PF, 1 ESI). No rate values
  were modified. Payroll use still requires adviser approval.
- [SQL verification](../hrms-backend/database/tests/database_verification.sql) passed 21
  checks including Unicode, pagination, 50401/50403/50404/50409, team boundaries, protected
  reads, stale versions, reporting cycles, exit clearance, soft deletion and token reuse.
  Confirmed zero employee, user, refresh token, location and audit rows after rollback.
- Regression results were a successful .NET Release build with zero warnings and errors,
  4/4 unit tests and 5/5 integration tests passing, and a successful Angular production
  build with 4/4 tests passing. No application code changed. Phase 4 has not started.

## Phase 2 · Scaffold implemented and runtime rechecked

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
| .NET tests | The initial Windows execution block was resolved on recheck. Release passed 4 unit and 5 integration tests. |
| API startup | Live localhost check passed. Health and OpenAPI returned HTTP 200 and the protected version endpoint returned HTTP 401 with ProblemDetails. The temporary process was stopped. |

**Pending verification.** Opening the solution in the Visual Studio IDE and the live dashboard-to-API connection have not been checked. API record-scope tests belong with the first data endpoints.

## Phase 1 · Design awaiting owner decisions

- [PLAN.md](PLAN.md) contains the MVP scope, architecture, logical ERD, API permissions, role matrix, Angular routes and risks.
- Waiting for [six business decisions](PLAN.md#6-decisions-for-the-owner) on pay periods, attendance, leave, salary, workforce and locations, and shifts. The access matrix is proposed. Statutory rules still require professional review.
- The last local database check reached SQL Server Enterprise Evaluation on `localhost`. The documented development target is Developer or Express.
- Phase 1 delivered documentation only. No SQL scripts were applied.
