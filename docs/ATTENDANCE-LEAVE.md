# Attendance and leave

## Explore the local demo

[Start both applications](../README.md), then [retrieve a demo password](DEMO-DATA.md). Sign out before switching roles. All time screens use Indian local dates and times. The Phase 6 sample was loaded in December 2026. Choose that month to see the original examples.

| Sign in as | Try |
|---|---|
| `employee01@hrms.example` | Open **Time clock**, check in, then check out. **Attendance → Regularisation** contains a sample missed check-out. **Leave → Leave requests** shows a pending request. |
| `manager01@hrms.example` | Open **Attendance approvals** or **Leave approvals** for EMP008. Decisions affect the example data. You can act on direct reports only. |
| `employee02@hrms.example` | Find the approved morning leave for EMP009, check its ledger and try cancelling it in an open month. |
| `hradmin@hrms.example` | Manage shifts, calendars, imports, balances and leave policies. Review approval queues across locations. |
| `manager02@hrms.example` | Select a date on the **Team calendar**. Confirm that EMP009 appears and indirect report EMP019 stays outside the list. |

**Development data only.** The five sample types are Casual, Sick, Earned, Compensatory Off and Leave Without Pay. Their location policies are manual and cover the demo year. Each employee received five example days per paid type via ledger adjustments. The unpaid example permits a sample negative balance. Earned leave demonstrates the sandwich option. No automatic statutory entitlement or official holiday list is supplied. Confirm actual rules before use.

The opt-in [demo SQL](../hrms-backend/database/demo/Seed-Time.sql) requires the Phase 5.1 workforce marker on local `HRMS_Dev`. On an untouched workforce installation, run after the migrations with Windows authentication.

```powershell
sqlcmd -S localhost -E -d HRMS_Dev -b -W -f 65001 -i hrms-backend/database/demo/Seed-Time.sql
```

This sets Saturday and Sunday off on the three demo shifts and adds sample calendars, manual policies, balance entries, punches, corrections and leave requests. A completion marker protects subsequent edits. It never closes a month.

## Schedule and attendance

1. Under **Shifts**, set start/end clock times, overnight flag and weekly offs. An explicitly empty weekly-off selection means no weekly off. Missing configuration is flagged separately.
2. Open **Shift assignments**. Close an existing assignment before adding a replacement. Ranges are inclusive. For a change on 1 April, the old assignment ends on 31 March.
3. Under **Holidays**, add a dated calendar per location, then add its holiday dates. The employee's assignment history determines the applicable location.
4. Use **Time clock** for server-timestamped self-service punches. Review actual time pairs under **Attendance**. A night shift spanning midnight belongs to its starting date. A missing pair, mixed sources or work during a full leave day needs review.
5. Submit a correction with the working date, actual in/out times in IST and a reason. The latest approved correction replaces the day's interpreted interval. The original punches remain available. A manager or HR can approve or reject. Self-approval is blocked.

### Device files

Start with the [CSV example](../hrms-front-end/public/punch-template.csv). Use UTF-8, comma separators, one header and up to 100 records per batch, at most 200 KB in the UI. Split larger exports into batches with headers. The four mapped columns must identify an HRMS employee code, a local IST timestamp such as `2026-12-15 14:00:00`, an `IN` or `OUT` direction, and a device ID. Quoted fields are supported. Never include fingerprint images or biometric templates.

Use **Attendance → Biometric import**. Map the four headers and preview. Errors identify row numbers. Correct invalid rows and preview again. The API revalidates the batch on commit. Invalid rows block the batch, exact repeats are skipped, and distinct web/device events on the same day are flagged for review. Importing the same file twice should add zero punches on the second attempt.

## Leave and balances

1. Create a type under **Leave types**. Its code and paid status are fixed. Deactivate it to stop new applications.
2. Under **Leave policies**, choose a location, type, effective interval, year-start month, eligibility delay in days and posting frequency. Set minimum and maximum duration, half days, sandwich, carry-forward and negative limits. Use zero to disallow overdrafts. End an existing policy before adding its replacement.
3. For manual policies, use **Leave ledger → Adjust balance** with a signed amount and a reason. For monthly or yearly policies, HR runs **Post accruals** for each month in chronological order. This is an operator action. No background scheduler is installed. The year-opening posting expires credit above the carry cap before new credits. Monthly instalments use differences between cumulative rounded entitlements. Proration uses remaining eligible calendar days in the opening period.
4. Apply for full days or a single morning or afternoon. The same session cannot be reserved twice across leave types. When sandwich is enabled, non-working days between the first and last working dates within that request count. Separate requests are evaluated independently. Split at policy or location changes.
5. Pending requests reserve availability. Approval posts dated debits. Rejection releases the reservation. Cancelling an approved request posts matching credits and preserves the original entries. Month-end **Balance** includes posted entries and **Available** includes pending reservations through that date.
6. Select **Team calendar** to view approved absences and days off. Select a day to narrow the list. Calendar responses omit reasons, leave types and balances.

## Month close and payroll handoff

HR reviews daily statuses and outstanding approvals across all locations before locking a completed calendar month. Absences without punches appear for review. Missing punches, mixed sources, full-day leave conflicts, unconfigured days and pending requests prevent close. A lock stores daily snapshots including historical shift, location, calendar flags, worked minutes and leave units. Corrections and requests touching a locked month are blocked, including multi-month requests.

**Unlock** requires the current row version and a reason. Reclosing creates another snapshot. The future payroll transaction must call `att.usp_Period_Claim` with its authenticated preparer and month start and use the returned snapshot ID. An open month cannot be claimed. After a successful claim HR cannot unlock it. No payroll calculation or payment is performed in this phase.
