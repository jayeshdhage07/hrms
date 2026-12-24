# Phase 9 remediation register

Windows development verification on 24 December 2026. Locations refer to the resulting implementation. API files are relative to `hrms-backend/src/Hrms.Api`, migrations to `hrms-backend/database` and UI files to `hrms-front-end/src/app`. This register tracks the approved review against the repository rules and ASVS control areas. Production deployment and independent assurance remain separate.

## High priority

| ID | Control and implementation | Evidence and remaining work |
|---|---|---|
| H01 | Authentication, `Security/AuthenticatorFlow.cs:14`, `Security/BrowserSecurity.cs:10`, `041_session_assurance.sql:18` | Password verification starts a five-minute challenge. Time-based authenticator codes and recovery codes are single-use. Recent verification protects privileged changes. Protect initial enrollment and agree a lost-device recovery procedure. |
| H02 | Historical data integrity, `042_financial_history_and_scope.sql:119` | Salary, declaration, run membership or exit records prevent directory retirement. Use the exit workflow. Both calculated and locked payroll scenarios were tested. |
| H03 | Uploaded files, `../Hrms.Infrastructure/Documents/WindowsFileInspector.cs:20`, `../Hrms.Infrastructure/Documents/SafePages.cs:1` | Restricted quarantine, Defender, OCR, reconstruction and encrypted storage. Two real Windows document tests passed. OCR can miss identifiers. Require prior review and redaction. Existing files were not rewritten. |
| H04 | Privacy operations, `Controllers/PrivacyController.cs:9`, `043_privacy_workflow.sql:47` | Personal and officer cases, policy version, consent, withdrawal, holds and incidents. [Readiness checklist](PRIVACY.md) covers manual evidence, approved schedules, contact, notices and response. |

## Medium priority

| ID | Control | Resulting location and limits |
|---|---|---|
| M01 | Response headers | `Security/BrowserSecurity.cs:49`, `hrms-front-end/public/web.config:1`, Angular development host. Verify deployed web host headers separately. |
| M02 | Session maximum | `041_session_assurance.sql:18`. Both bearer lookup and rotation require a verified family within 14 days. |
| M03 | Compromised passwords | `Security/PasswordScreen.cs:8`. Supply and maintain the offline digest list for production. |
| M04 | Audit minimization | `042_financial_history_and_scope.sql:160`. Withdrawals use controlled reason codes. Review historical free text separately. |
| M05 | Bounded exports | `Controllers/ReportsController.cs:47`, `044_reporting_and_payroll_queries.sql:307`. Report CSV streams after authorization. Formula-prefix protection remains. SQL bounds exports at 50,000 rows, using candidate employee-days for attendance. Payroll file generation remains buffered with a 64 MiB result JSON limit and the row cap. Validate these operational limits under production load. |
| M06 | Least privilege | `042_financial_history_and_scope.sql:225`. Local runtime role has 125 individual execute grants after 043. No schema-wide grant, table access or bootstrap grant. A privileged Windows login can still have additional access. Verify the deployed service identity. |
| M07 | SQL client integration | `../Hrms.Infrastructure/Hrms.Infrastructure.csproj:11`. Matched SqlClient and Azure extension 8.0.0. Azure authentication has not been exercised. |
| M08 | Proxy boundary | `Security/BrowserSecurity.cs:31`. Configure only known immediate proxy addresses. No wildcard forwarding. |
| M09 | Sign-out failure | `core/auth/auth.service.ts:109`. Local credentials clear immediately. Pending logout is retried on restoration in the same tab. An offline browser cannot guarantee server revocation until contact resumes. |

## Lower priority

| ID | Control | Resulting location |
|---|---|---|
| L01 | API hosts | `appsettings.json:8` limits the default to loopback. |
| L02 | Manager identifiers | `042_financial_history_and_scope.sql:5` returns manager identifiers from the scoped join in directory, detail and history. |
| L03 | Password recovery delivery | `Security/ResetMail.cs:10` protects disk jobs, retries and expires them. Tested restart and expiry without contacting SMTP. Use one worker per queue. |
| L04 | Database isolation | [Database setup](DATABASE.md). Both local databases returned 1 for `is_read_committed_snapshot_on`. |

## Query checks

- P01 and P02, migration 044 lines 5–62. A covering punch index supports time ordering. Closed months use recorded snapshots. Open months without status search page eligible dates before calculating daily details. Searched open pages still compute statuses. The old and new procedures returned identical ordered data and totals for twelve comparisons on November and December 2026. Cases included two pages, employee code and status filters and an empty page. Only a SQL aggregate warning differed.
- P03, line 63. Month locking filters employment dates while retaining the period guard. P04 and P05, lines 106 and 209. Prior payroll data and JSON person inputs are staged once per invocation. Coverage derives from the work month and prior tax from payment dates. P06, lines 7–11 and 384. Date and actor indexes support the audit viewer. Substring searches can still scan.
- P07, `009_employee_procedures.sql:177`. The sampled employee update averaged four logical reads. Query Store did not establish lock contention for query 217. Retain the existing history index and reporting-line serialization. Recheck with representative concurrent updates before changing this path.

On local demo data, the last SQL Server elapsed times on repeated first-page calls for 20 rows were 88 ms before and 10 ms after for December, 88 ms before and 23 ms after for November. These are illustrative individual observations. No production-scale throughput claim is implied. The other operations were checked functionally.

## Verification boundary

The rollback SQL fixture covers unauthenticated, own, team, cross-user and stale-record cases. .NET tests cover authentication, session revocation, file handling, payroll transitions and reports. Angular tests use an HTTP test backend. The API smoke check used a temporary local port with a separate empty mail queue. See [progress](PROGRESS.md) for exact counts and the [UI checklist](UI-TEST-CHECKLIST.md) for manual checks. No real employee data deletion, outbound notifications, production security configuration or independent penetration test was performed.
