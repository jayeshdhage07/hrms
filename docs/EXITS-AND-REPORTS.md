# Phase 8 · Exits, dashboards and reporting

Use the [database runner](DATABASE.md) through migration 040, then restart the API and Angular app using the [README](../README.md). Sign in again to load current grants. The [automated scenarios](../hrms-backend/tests/Hrms.IntegrationTests/ExitTests.cs) use rollback transactions. A manual trial persists changes and can revoke a real account. Use disposable test identities.

## Resignation and clearance

1. HR opens **Exits & settlements → Policies**. Choose the employment category, effective date, notice days, earned leave type and monthly wage divisor. Only paid, active leave types can be designated. The development starting point is 30 calendar days for each category. The leave type and divisor require an explicit choice. For a trial the time demo includes DEMO-EL. Later policy versions supersede earlier ones from their effective date.
2. An employee or manager submits their own resignation. The server assigns their employee ID and the IST request date. HR can record a dated resignation on behalf of an employee. The notice end is the request date plus the applicable notice days. One open request is allowed per employee. The employee can withdraw before acceptance. HR can reject with a reason.
3. HR confirms the last working day before attendance close. First resolve later leave and assignments, transfer live direct reports, and transfer administrator duties where applicable. A positive notice recovery needs a shortfall and a documented HR authority reference. No daily recovery rate is assumed.
4. Set clearance owners for Reporting Manager, HR, IT, Administration and Finance. Add or remove items to match the exit. At least one is required. A department label never grants access. Each owner needs Exit.Clear for the departing employee. HR may reassign pending tasks. Only the assignee can complete a task.
5. Acceptance fixes the employment end date for attendance and regular payroll. Access ends after the confirmed last working day in IST. A backdated acceptance can disable the account immediately. Authentication checks enforce the cutoff and a hosted task runs each minute while the API is running. The cleanup disables the account and closes live refresh and reset credentials. HR closes the exit after publication with a receipt reference. Closure records the final employment history end date.

## Settlement

- Complete all clearance items, resolve pending leave, and run [regular payroll](PAYROLL.md) through the last day. Lock the final salary month and earlier open runs. Prepare the settlement after the last day using a separately authorised payroll account.
- Reconcile locked salary net against the amount already paid. The difference stays in the regular payroll payment channel. The additional settlement net contains earned leave encashment plus gratuity less HR-authorised notice recovery, advances, loans, asset recovery and additional tax withheld. The statement also shows the combined outstanding amount at calculation. Never pay both the combined total and the payroll balance.
- Use verified monthly wage bases before partial-month proration. Confirm service continuity, tax and recovery amounts externally and supply a non-sensitive evidence reference. Encashment uses the positive earned balance at exit multiplied by the verified monthly leave wage and divided by the effective policy divisor. A negative leave balance, missing rules, overpayment or negative settlement requires review.
- Development gratuity uses the provisional [project compliance inputs](COMPLIANCE-IN-MH.md) for April 2026 through March 2027. The calculator counts both joining and last working days. It rounds an ordinary service remainder above six months to another year, and uses anniversary-based pro rata service for the fixed-term example. See [Code on Social Security, section 53](https://www.indiacode.nic.in/indiacode/bitstream/123456789/16823/1/aA2020-36.pdf#page=45) and the [Ministry guidance](https://www.labour.gov.in/static/uploads/2026/11/da640b1558a315e81e22ce5ac12f463f.pdf#page=21). An adviser must confirm eligibility for the specific exit, especially early fixed-term resignation, service interruptions, the wage basis and cap. Intern and contractor cases require separate review. No statutory amount is activated for production by the development seed.
- An independent payroll checker withdraws a calculation for correction or approves and locks it. The server compares the source snapshot again and debits encashed leave once in the same transaction. Each withdrawn version is retained. Approval is irreversible through the API. Publication releases the PDF. Payroll can download and securely deliver it to a former employee after login has ended. The system does not send it or initiate a payment. Additional withholding is an entered reconciliation amount, with no automatic tax filing or amendment of locked TDS extracts.

## Dashboard and reports

The dashboard builds each card from its source grant. Administration sees security activity, HR sees workforce movement, managers see direct reports and approvals, payroll sees locked pay totals and work queues, and employee self-service shows scoped time, leave and payslip information. An account with multiple grants can see several sections. Payroll totals cover locked payments this month to date. Current-day attendance is provisional.

Report dates are inclusive in IST, with a maximum span of 366 days. Lists are paged. CSV includes all filtered rows in the authorised scope. It requires Report.Export and the source grant. Text is quoted and escaped, control characters are replaced and spreadsheet expression prefixes are neutralised, including invisible leading characters. Numeric fields stay numeric in the source.

| Report | Definition |
|---|---|
| Headcount | Opening immediately before the first day, joins and exits during the range, closing after departures on the last day. Location and department use the assignment at each boundary. Transfers can change group counts. |
| Attrition | Exits divided by average opening and closing headcount, shown as a percentage. A zero denominator produces an empty value. |
| Attendance | Employee code, location, work date, status, minutes worked and leave days. Locked months use their snapshots. Open periods use current attendance. |
| Payroll | Locked regular runs by payment date, employee code, run number, gross, TDS and net. Additional settlements stay separate. |

Team scope follows the current direct manager. Historical reporting is limited to employee records still available in that scope. HR and payroll have export grants for their own reports. Managers can view team data without an export grant. The read-only audit viewer filters on IST dates, account ID, action, entity and numeric record ID. It omits raw JSON, credentials, identity fields and free-form payloads.

## API map

All routes are under `/api/v1`. The authenticated user supplies the actor through the token. Use the latest row version for each action.

| Resource | Permissions |
|---|---|
| GET exits, exits/{id}, exits/{id}/clearances | Exit.Read with employee scope |
| POST exits, exits/{id}/withdraw | Exit.Request for self |
| POST employees/{id}/exits, exit acceptance, rejection, assignment and closure | Exit.Manage |
| GET exits/{id}/owners, GET and POST exits/policies | Exit.Manage |
| POST exits/{id}/clearances/{itemId}/complete | Exit.Clear plus assignment |
| POST exits/{id}/settlements | Payroll.Prepare |
| POST settlements/{id}/approve or withdraw | Payroll.Approve and independent checker |
| POST settlements/{id}/publish | Settlement.Publish |
| GET settlements/{id} or settlements/{id}/statement | Settlement.Read within employee scope, PDF after publication |
| GET dashboard | Signed in and source-specific grants |
| GET reports/headcount, reports/attrition, reports/attendance, reports/payroll | Report.Workforce, Report.Time or Report.Payroll, with Report.Export additionally required for /csv |
| GET audit/events and audit/events/{id} | Audit.Read with All scope |
