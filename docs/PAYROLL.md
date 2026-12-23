# Maharashtra payroll · Phase 7

[Calculation baseline with ten examples](PAYROLL-CALCULATION-SPEC.md) · [Migration instructions](DATABASE.md) · [Attendance close](ATTENDANCE-LEAVE.md)

## Trial run

Use fictional employees and a disposable development database for manual payroll trials. A successful calculation **permanently claims the attendance lock**, even if the payroll is later withdrawn. A draft reserves each employee for that month. The automated integration scenarios run in rollback transactions.

1. Apply migrations through 034. Restart the API and Angular app using the [README](../README.md). Sign in again to refresh permissions. Use two separate payroll accounts, one for preparation and one for independent checking. The existing PayrollAdmin role has both permissions. An employee account needs a linked employee for self-service.
2. Check joining date, location, historical employment, shift and attendance for the entire month. Enter effective bank and statutory records covering payment day. Resolve exceptions and lock a completed month in Attendance.
3. Under **Payroll → Components**, define monthly items once. Wage contributes to included pay. Excluded contributes to the add-back test. Other contributes to cash earnings outside that test. Classify reimbursements and authorised deductions separately. Confirm tax and PT flags. Keep personal identifiers out of names, notes and references.
4. Under **Structures**, enter the component ID and a fixed monthly amount, or a percentage with another component ID as its base. Use **Assignments** to apply the structure, coverage, eligibility and exemption choices. To revise salary, end the prior assignment and add a dated replacement. Check coverage evidence, including low-wage or disability exemptions. Use Continue only for verified coverage carried in from outside payroll. History of coverage in locked payroll is carried within the configured contribution period. Reassess at the boundary.
5. In **Tax declarations**, submit for the April-start tax year. An employee submits for themselves. Payroll can submit for a selected employee. Verify supporting evidence, residency, age, valid PAN, regime, previous employment and applicable deductions before accepting. Record the evidence reference in the review note. The employee cannot verify their own declaration. A pending declaration blocks calculation. For variable future pay enter the total projected taxable salary remaining after this payment. Supply a projection when queued revisions or partial future months change expected pay.
6. Create a draft for a wage month and payment date in that month. Add each employee once. Open the run and review unexplained days. Confirm the unpaid portion in half-day units and record HR's reason. Enter zero for fully excused absences. Approved unpaid leave comes directly from the snapshot. Use a source result ID, amount and unique authorisation reference for a positive taxable wage correction. Check the recovery box only with authority to recover employee differences.
7. Confirm **Calculate**. Review the employee breakdown, statutory bases, gross, projected tax and net. Recalculation retains the previous revision. An independent user approves and then locks the current revision. A checker can withdraw before lock with a reason. Changed inputs require recalculation. Locking cannot be undone.
8. After lock, reconcile the masked bank advice and scheme registers, then release payslips. Employees download the released PDF under **Payslips**. Enter a challan only after actual deposit and reconciliation. The allocation equals the locked TDS of this run. Leaving it blank keeps that amount pending.

For the P01 trial, use a male employee on ₹9,000 monthly included wage for all of June 2026, capped PF with pension, eligible LWF, ordinary ESI assessment, no exemptions, verified new regime and no unpaid time. Expected net is **₹7,652**. Compare the result, PDF and bank advice before release.

## API and access

All routes below are under `/api/v1/payroll`. Use GET for lists and downloads, POST for changes. Lists accept `search`, `pageNumber` and `pageSize` up to 100. Mutations against an existing version carry its base64 `rowVer`. The actor always comes from authentication.

| Route | Required permission |
|---|---|
| components, structures | Payroll.Configure |
| salaries, salaries/{id}/close | Salary.Manage |
| declarations list | Tax.Read within employee scope |
| declarations submission | Tax.Submit for self |
| declarations/employee/{id}, declarations/{id}/review | Tax.Review |
| runs list, runs/{id}/members | Payroll.Read |
| runs creation, runs/{id}/adjust or calculate | Payroll.Prepare |
| runs/{id}/approve, withdraw or lock | Payroll.Approve and independent of all makers |
| runs/{id}/publish | Payslip.Publish |
| payslips, payslips/{id} | Payslip.Read within employee scope, released only |
| runs/{id}/bank | Payroll.Export |
| runs/{id}/registers/{kind} | Report.Payroll |
| runs/{id}/deposit | Tax.Review |

## Results and limits

- The sample policy applies only to April 2026 through March 2027. It is unverified. The API requires verified configuration outside Development, the company in org.Company and a TAN in secure configuration under `Payroll:Tan`. Do not promote the development database. Use a new reviewed, effective-dated migration after the adviser validates the rates, wage classification, coverage, exemptions, rounding, deduction limit, minimum wages and tax-year settings. Missing or overlapping rules block processing.
- The baseline covers ordinary resident salary cases, regular same-month payments and aggregate authorised adjustments. Special-rate income, nonresident tax, old-regime senior bands, surcharge, unusual relief and tax refunds require separate review. Do not approve unsupported declarations. Separate payment months, mid-month membership changes, off-cycle runs and final settlement are outside this calculation path. A source result accepts one consolidated wage correction. Review references and population carefully before saving.
- PF, ESI, PT and LWF CSVs cover the selected run. Source-month arrears are separate differences. The PF administration amount appears once per run, net of prior locked amounts for the same month. Reconcile net as earnings plus reimbursements less employee deductions. Employer charges stay separate.
- The PDF uses fixed-width ASCII text. Use ASCII codes for readable identifiers. The bank CSV is masked reconciliation advice. No payment instruction is sent.
- Form138 lists payment-level data across locked runs in the selected quarter. Form130 groups the tax year by employee through the latest locked payment and shows projected figures separately. Both use payment date as deduction date. One full allocation per run is supported. Reconcile deposits and any pending amounts to challans. These are masked preparation extracts. Official schema validation, submission, certificate generation and bank-specific uploads remain separate.
- Before live use, reconcile a parallel month against an adviser-approved payroll and test key recovery and access controls. Never put actual PAN, account numbers, TAN, personal identifiers or secrets in source control.
