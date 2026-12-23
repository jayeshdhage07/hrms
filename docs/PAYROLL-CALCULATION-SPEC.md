# Phase 7 · Maharashtra payroll calculation specification

**Approved calculation baseline · Version 1 · Tax year 2026–27 · INR**

This document defines the expected behaviour of the payroll engine. It follows the [compliance notes](COMPLIANCE-IN-MH.md), [monthly close plan](PLAN.md) and [Phase 6 attendance contract](ATTENDANCE-LEAVE.md). The examples use independent fictional employees. The amounts illustrate calculations only. They do not establish minimum wages, company benefits, tax advice or authority to pay anyone.

**Approved for implementation and testing.** Owner approval establishes test expectations. A payroll adviser must separately validate current notifications, coverage, component classification, rounding and reporting formats before production use. Keep any unresolved rule inactive and block the affected calculation with an explanation.

## 1. Decisions for the owner

| Decision | Approved for the ten tests | Effect of a different choice |
|---|---|---|
| Pay period and payment | One IST calendar month, paid in the same month for these examples. Record the actual payment date separately. | A different pay date can change the tax year, quarter and TDS. |
| Proration | Divide recurring monthly earnings by actual calendar days. Include joining and last working dates. Pay scheduled holidays and weekly offs inside service. | A fixed 30-day or scheduled-day divisor changes P06 and P07. |
| Unpaid time | Deduct only confirmed unpaid units. One half day counts as 0.5. Require HR resolution of unexplained absence and partial absence. | A missing punch alone cannot create an unpaid day. |
| PF basis | Existing ordinary EPF and EPS members, contributions capped at the applicable monthly ceiling, no voluntary or higher-wage election. | Actual-wage PF, EPS exclusion, VPF and special rates need separate eligibility and calculation records. |
| Corrections | Recalculate each affected original month, recover only authorised employee differences from the corresponding arrears and post a separate adjustment in an open run. | P08 assumes authorised recovery. Do not default a missed prior deduction to a current salary recovery. |
| Salary TDS | Project the year, spread remaining tax over remaining equal monthly payments including this one, round each to rupees and reconcile at the last payment. | Uneven future pay, previous employment or early exit requires re-projection. |
| Output | Masked reconciliation advice, registers, PDF payslips and tax reporting data. | A bank-upload file requires the bank's layout and a separately authorised secure delivery arrangement. |

## 2. Inputs and calculation order

1. **Select the population.** Use the confirmed employment dates, historical Maharashtra work location and dated salary assignment. Split the month at pay revisions, transfers, joining, exit and rate changes. Reject missing or overlapping assignments. Check duplicates across regular payroll, off-cycle adjustments and final settlement.
2. **Claim the time snapshot.** In the calculation transaction call the existing `att.usp_Period_Claim` with the authenticated preparer and month start. Preserve the exact `PeriodLockId`. A failed calculation rolls back its claim. Read paid/unpaid classification and the approved leave-day units as of that close. Phase 6 stores total leave units on daily snapshots. Capture the matching leave type, paid flag and session breakdown as additional immutable payroll inputs. Block if the breakdown does not reconcile.
3. **Calculate earnings.** Each component specifies the effective dates, fixed or percentage basis, dependencies, proration treatment, taxability and statutory classification. Detect cycles. Compute each recurring component as monthly amount × payable units in segment ÷ calendar days in month. Payable units equal in-service days less confirmed unpaid sessions. Count a session at most once across absence, unpaid leave and sandwich days. Preserve authorised one-offs and arrears separately. Show LOP as an earnings reduction once. Never subtract it again at net pay.
4. **Establish separate bases.** Compute cash gross, qualifying remuneration, social-security wages, PF/EPS/EDLI bases, ESI eligibility and contribution wages, Maharashtra PT salary and projected taxable salary separately. Employer costs and noncash benefits do not increase the employee's bank transfer.
5. **Apply rates.** Resolve the correct effective-dated rule for the original wage period, jurisdiction, scheme, membership and exemptions. Prefer specific overrides such as February PT. Record the rule ID, version, base, raw value and rounded result. Block ambiguous or missing rules. The existing 12 rate rows are provisional and incomplete.
6. **Calculate employee deductions and employer charges.** Keep both sides separate. Net pay equals cash gross plus approved cash reimbursements less employee PF/VPF, ESI, PT, LWF, salary TDS and other authorised deductions. Block negative net or a deduction-limit exception for review. Do not suppress a mandatory tax or contribution to force a payout.
7. **Reconcile.** Verify each employee's net, the employer PF split, component totals and the bank reconciliation. Totals on payslips, registers and tax summaries must derive from the same locked version. Repeated calculation against identical inputs must reproduce the same money values without duplicate payments or postings.

Use decimal arithmetic throughout. Preserve intermediate precision through proration and percentages. Round monetary lines to paise, ties away from zero, except for the specific scheme rules below. Reconcile any segment rounding residual to the original component. Never round payable days to whole days.

## 3. Statutory rules to configure

### Wages and deduction protection

For each month classify included pay **B**, counted exclusions **X**, and qualifying remuneration **R** under the applicable wage definition. For the cash-only examples plus qualifying employer PF, R = B + X. Add-back = max(0, X − 50% × R). Statutory wages = B + add-back. The add-back changes the contribution base only. It is not a second earning. Record employer PF inclusive of pension once when required. Include applicable overtime and statutory bonus in the test and keep gratuity, ESI and other excluded retirement costs outside it as directed. Do not treat every allowance as excludable. Where employer PF depends on this base, require a consistent result after applying the cap and rounding. Escalate non-reconciling inputs.

Check the separate wage-deduction limit against the legally applicable wage base. Route exceptions to payroll review with an itemised explanation and any authorised recovery schedule. The two 50% tests serve different purposes. See the Ministry's [March component guidance](https://www.labour.gov.in/static/uploads/2026/03/a4ccf4c6d97c4f1f36a6d83f8c64213d.pdf) and [November FAQs on monthly wages, deductions and coverage](https://www.labour.gov.in/static/uploads/2026/11/da640b1558a315e81e22ce5ac12f463f.pdf).

### PF, EPS and EDLI

- The ceiling changed from ₹15,000 to ₹25,000 on 17 September 2026. For the full-month continuing member in P02, calculate 16 days under the old rule and 14 under the new rule, aggregate the bases and produce one wage-month record. A newly covered member or a member newly joining EPS needs separate membership dates. [Ministry announcement](https://www.pib.gov.in/PressReleasePage.aspx?PRID=2314111) and [EPFO employer portal](https://unifiedportal-emp.epfindia.gov.in/epfo/) with [revision FAQ, examples 7 and 12](https://arfma.org/resources/government-circulars/epfo-wage-ceiling-faqs-2026.pdf).
- For the ordinary members below, employee PF and total employer PF each equal 12% of the PF base. Employer EPS = 8.33% of the eligible pension base. Employer EPF = total employer PF less EPS. Round employee PF, total employer PF and EPS separately to the nearest rupee, half up, then take the residual. If EPS is inapplicable, its share is zero. Keep EPS out of employee deductions. Validate the split and actual filing precision against ECR before release.
- For these examples EDLI is 0.5% of covered EDLI wages. Show employee-level employer cost estimates to paise. Reconcile return rounding separately. Calculate administration charges at establishment level on eligible aggregate EPF wages. The project proposes 0.5% with a ₹500 minimum for the normal contributing establishment, subject to confirmation of establishment category, minimum and exemptions. Never charge ₹500 per employee. [EPFO contribution breakdown](https://pmvbry-cdn.epfindia.gov.in/wp-content/uploads/2025/08/Annual_Report_2023-24.pdf#page=83).

### ESI

Classify coverage before calculating contributions. Test the ordinary entry ceiling inclusively at ₹21,000, with a separate ₹25,000 ceiling for qualifying disability cases. Check dated coverage records and the applicable contribution period. A covered employee crossing the threshold during a period stays covered through its end. Apply the rates to the entire contributory amount while covered. A partial salary month alone does not establish eligibility. Check low daily wage and disability exemptions separately.

Employee share = 0.75% and employer share = 3.25%, each rounded **up** to a whole rupee. Preserve exact whole amounts. See [Social Security (Central) Rules 2026, rule 19](https://www.labour.gov.in/static/uploads/2026/05/49aa9b62c2125499c37399b90e969d67.pdf#page=159), [Ministry FAQ 124](https://www.labour.gov.in/static/uploads/2026/11/da640b1558a315e81e22ce5ac12f463f.pdf#page=25), [earlier coverage limits](https://www.pib.gov.in/PressReleasePage.aspx?PRID=2149347) and [Gazette S.O. 6339(E), effective 21 November 2026, reproduced copy](https://www.key4comply.com/wp-content/themes/key4comply/docs/notifications/2026/esi-ceiling-notification-20-november-2026.pdf). Retain separate effective dates across this transition.

### Maharashtra professional tax and LWF

Use covered regular salary and applicable perquisites for PT. Exclude bonus and gratuity under the state definition. Check statutory exemptions first, including evidence and dates. Apply the statutory category explicitly. If it cannot be determined, seek review. Apply one monthly liability, including in partial months, subject to the annual ₹2,500 limit. [Maharashtra PT Act, sections 2 and 3 and Schedule I](https://www.mahagst.gov.in/public/uploads/mvatservices/1760346808Maharashtra%20Profession%20Tax%20Act%201975.pdf#page=29).

| PT category and monthly base | Other months | February |
|---|---:|---:|
| Men up to ₹7,500 | 0 | 0 |
| Men above ₹7,500 through ₹10,000 | 175 | 175 |
| Men above ₹10,000 | 200 | 300 |
| Women up to ₹25,000 | 0 | 0 |
| Women above ₹25,000 | 200 | 300 |

LWF applies only to covered establishments and eligible employees on the register at **30 June or 31 December**. Record employee ₹25 and employer ₹75 once per eligible half-year. Check managerial and supervisory exclusions. A June or December payslip by itself does not prove coverage. The contribution reference date and remittance deadline are separate. [Maharashtra Labour Welfare Fund Act, sections 2 and 6BB](https://www.indiacode.nic.in/bitstream/123456789/19974/1/the_maharashtra_labour_welfare_fund_act.pdf#page=10).

### Salary TDS for tax year April 2026 through March 2027

Use section 392 for applicable payments. Project year-to-date and remaining salary, taxable arrears, benefits, previous-employer income, verified tax credits and permitted declarations. Apply the standard deduction once across employment. Track the selected regime and evidence. The new regime is the default. Reproject after pay changes, proof decisions, joining or exit. Avoid double taxation of previously taxed amounts. Consider eligible arrears relief under section 157 only with the required evidence.

| Regime for examples | Progressive bands, in lakh rupees | Standard deduction capped at salary |
|---|---|---:|
| New | 0–4 nil, 4–8 at 5%, 8–12 at 10%, 12–16 at 15%, 16–20 at 20%, 20–24 at 25%, excess at 30% | ₹75,000 |
| Old, under 60 | 0–2.5 nil, 2.5–5 at 5%, 5–10 at 20%, excess at 30% | ₹50,000 |

Apply eligible resident rebate under section 156, up to ₹60,000 at taxable income through ₹12 lakh in the new regime or ₹12,500 through ₹5 lakh in the old regime. Apply marginal relief where eligible, special-rate restrictions, applicable surcharge above ₹50 lakh and 4% health and education cess on tax plus surcharge. Resolve age, residency, PAN status, special-rate income and regime-specific restrictions before finalising. Apply statutory annual rounding, then allocate the remaining liability. Where credits exceed projected liability, route for authorised adjustment. Do not create a negative deduction automatically.

Sources include [Income Tax Department salary TDS transition guidance](https://www.incometax.gov.in/iec/foportal/help/all-topics/e-filing-services/tds-compliance), [Income-tax Act 2025 as amended by Finance Act 2026](https://www.incometaxindia.gov.in/documents/d/guest/income_tax_act_2025_as_amended_by_fa_act_2026-pdf), and the [2026 tax rate memorandum](https://wmstatic-prd.incometaxindia.gov.in/documents/81799/11848482/memo-2026.pdf/fe530cfa-9c49-fc5c-4bfa-fc96fd5e7b7a?t=1770008674037#page=14).

## 4. Ten worked acceptance examples

Each ID is one independent test scenario. All workers are resident, under 60 and covered for PF and EPS on the dates stated. No additional deductions, employer incentives, exemptions or reimbursements apply. Except P05, regular cash pay in these examples is wholly includible wage pay. PT salary equals regular earned cash here. P01–P08 use the new regime with no other taxable income and projected annual salary below ₹12 lakh, so projected TDS is zero. Each applicable June or December case is on the qualifying register. P09 and P10 are alternatives for the same pay profile.

### P01 · June 2026 — PF below the old ceiling, male PT middle band and LWF

Earned pay ₹9,000. PF = 9,000 × 12% = ₹1,080. ESI = round up 67.50 = ₹68. PT = ₹175. LWF = ₹25. **Net = 9,000 − 1,080 − 68 − 175 − 25 = ₹7,652.** Employer EPS = round 749.70 = ₹750, EPF = ₹330. Employer ESI = round up 292.50 = ₹293. Employer LWF = ₹75.

### P02 · September 2026 — existing capped PF member at the transition

Male, full month ₹20,000, covered by ESI. PF/EPS base = 15,000 × 16/30 + 20,000 × 14/30 = ₹17,333.33. Employee and employer PF each ₹2,080. EPS before whole-rupee rounding = ₹1,443.87, leaving ₹636 employer EPF after rounding EPS to ₹1,444. Employee ESI ₹150, employer ESI ₹650. **Net = 20,000 − 2,080 − 150 − 200 = ₹17,570.** Assert one September return row with both source segments.

### P03 · October 2026 — ESI at the ceiling and female PT exemption

Woman entering the contribution period at ₹21,000. PF ₹2,520. Employee ESI = round up 157.50 = ₹158. Employer ESI = round up 682.50 = ₹683. PT zero. **Net = 21,000 − 2,520 − 158 = ₹18,322.** Boundary assertion within this case — a fresh ordinary entrant at ₹21,001 with no continuing coverage has zero ESI, PF ₹2,520, PT zero and net ₹18,481.

### P04 · December 2026 — ESI continuation above the ceiling and December LWF

Woman covered at the start of October, increased to ₹24,000 in December. Continue ESI through the applicable period ending in March. PF ₹2,880. Employee ESI = 24,000 × 0.75% = ₹180, employer ESI ₹780. PT zero. LWF ₹25 employee and ₹75 employer. **Net = 24,000 − 2,880 − 180 − 25 = ₹20,915.** Reassess coverage at the next period boundary.

### P05 · February 2027 — 50% wage add-back, capped PF and female February PT

Woman, ₹20,000 included pay plus ₹37,000 qualifying excluded cash allowances. Cash gross ₹57,000. Include ₹3,000 employer PF once in the remuneration test. R = ₹60,000, X = ₹40,000, permitted exclusion = ₹30,000. Excess ₹10,000 increases statutory wages to ₹30,000. The ₹25,000 capped base gives ₹3,000 employer PF, confirming the input. Employee PF ₹3,000. No continuing ESI. February PT ₹300. **Net = 57,000 − 3,000 − 300 = ₹53,700.** Salary and bank advice never include a second ₹10,000 earning.

### P06 · June 2026 — joiner on 16 June, male PT boundary

Monthly rate ₹15,000. Service 16–30 June inclusive, 15 of 30 days. Earned salary = 15,000 × 15/30 = ₹7,500. Employee PF ₹900. ESI = round up 56.25 = ₹57, employer ₹244. Male PT zero at exactly ₹7,500. Eligible on 30 June, so LWF ₹25 employee and ₹75 employer. **Net = 7,500 − 900 − 57 − 25 = ₹6,518.** No prior-employer income in this example.

### P07 · February 2027 — leaver, half-day loss of pay and male February PT

Monthly rate ₹22,400. Last day 14 February inclusive. Daily rate ₹800. In-service earnings ₹11,200. One confirmed unpaid half-day reduces pay by ₹400. Paid units 13.5 of 28, gross ₹10,800. PF ₹1,296. The employee was outside ESI at the period start and has no continuing coverage. PT ₹300. **Net = 10,800 − 1,296 − 300 = ₹9,204.** Exclude days after exit and prevent duplicate salary in final settlement. The example covers final regular salary only.

### P08 · December 2026 — arrears with a source-month PF ceiling crossing

Male, no ESI coverage. November wages corrected from ₹22,000 to ₹26,000. December regular salary ₹26,000 plus ₹4,000 November arrears. Original November PF ₹2,640, corrected ₹3,000, delta ₹360 recovered from the corresponding arrears under the example's authorisation. Employer EPS delta ₹2,083 − ₹1,833 = ₹250. Employer EPF delta ₹917 − ₹807 = ₹110. November PT remains ₹200, so no PT difference. December PF ₹3,000, PT ₹200 and LWF ₹25. **Net = 30,000 − 3,000 − 360 − 200 − 25 = ₹26,415.** Leave November locked, retain original references and reject a duplicate adjustment ID.

### P09 · January 2027 — new-regime salary TDS

₹1,50,000 each month × 12 = ₹18,00,000. Taxable = 18,00,000 − 75,000 = ₹17,25,000. Slab tax = 20,000 + 40,000 + 60,000 + 25,000 = ₹1,45,000. Cess = ₹5,800. Annual liability ₹1,50,800. TDS already withheld through December ₹1,13,100. Remaining ₹37,700 over three payments. January ₹12,567, February ₹12,567 and March ₹12,566 if unchanged. Existing capped member, no ESI. **January net = 1,50,000 − 3,000 − 200 − 12,567 = ₹1,34,233.**

### P10 · January 2027 — old-regime salary TDS

Same ₹18,00,000 annual salary. Deduct ₹50,000 standard deduction, ₹2,500 projected eligible annual PT and ₹1,50,000 verified section 123 savings, inclusive of eligible PF. Taxable ₹15,97,500. Slab tax = 12,500 + 1,00,000 + 1,79,250 = ₹2,91,750. Cess ₹11,670. Annual liability ₹3,03,420. TDS withheld through December ₹2,27,565. Remaining ₹75,855 ÷ 3 = ₹25,285. **January net = 1,50,000 − 3,000 − 200 − 25,285 = ₹1,21,515.** Reconcile actual PT paid and proof eligibility at final projection.

## 5. Expected test values

All amounts in rupees. Admin charges are an establishment-level check. The employer columns below must never reduce net pay.

| ID | Cash gross | Employee PF | ESI | PT | LWF | TDS | **Net** | Employer EPF | EPS | Employer ESI | Employer LWF | EDLI estimate |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| P01 | 9,000 | 1,080 | 68 | 175 | 25 | 0 | **7,652** | 330 | 750 | 293 | 75 | 45.00 |
| P02 | 20,000 | 2,080 | 150 | 200 | 0 | 0 | **17,570** | 636 | 1,444 | 650 | 0 | 86.67 |
| P03 | 21,000 | 2,520 | 158 | 0 | 0 | 0 | **18,322** | 771 | 1,749 | 683 | 0 | 105.00 |
| P04 | 24,000 | 2,880 | 180 | 0 | 25 | 0 | **20,915** | 881 | 1,999 | 780 | 75 | 120.00 |
| P05 | 57,000 | 3,000 | 0 | 300 | 0 | 0 | **53,700** | 917 | 2,083 | 0 | 0 | 125.00 |
| P06 | 7,500 | 900 | 57 | 0 | 25 | 0 | **6,518** | 275 | 625 | 244 | 75 | 37.50 |
| P07 | 10,800 | 1,296 | 0 | 300 | 0 | 0 | **9,204** | 396 | 900 | 0 | 0 | 54.00 |
| P08 | 30,000 | 3,360 | 0 | 200 | 25 | 0 | **26,415** | 1,027 | 2,333 | 0 | 75 | 140.00 |
| P09 | 1,50,000 | 3,000 | 0 | 200 | 0 | 12,567 | **1,34,233** | 917 | 2,083 | 0 | 0 | 125.00 |
| P10 | 1,50,000 | 3,000 | 0 | 200 | 0 | 25,285 | **1,21,515** | 917 | 2,083 | 0 | 0 | 125.00 |

P08 includes the November delta in both PF splits and ₹15 incremental EDLI. Preserve separate original-month and current-month register lines. These ten scenarios span different periods and must not be summed into a single bank batch.

## 6. Run controls, outputs and acceptance

**Draft → Calculated → Approved → Locked**

- **Draft** records the period, employees, salary versions and preparer. Validate coverage, declarations, rates, attendance and duplicate inclusion before calculation.
- **Calculated** freezes a numbered result and its input snapshot. Recalculation creates a fresh version, retaining history and all makers. Approval requires current inputs, balanced totals, no blocking issues and an independent authorised checker. Reject self-approval even when one account has both permissions.
- **Approved** references the exact checked version. No edits in place. A pre-lock correction requires documented withdrawal, a new version and fresh independent approval. Lock atomically with a version check.
- **Locked** freezes all monetary lines, source references and approval evidence. Reprints use the locked facts. Corrections become linked adjustments in later periods. Log every mutation, salary read, approval, download and export. Enforce permissions and employee scope in the API and procedures.

| Output | Required reconciliation |
|---|---|
| Payslip PDF | Period, masked employee identifiers, payable days, LOP, earnings, arrears by source, deductions, employer information separately, net and version. Employees see only their own released documents. |
| Bank advice | Masked account reference, payment reference and net for each payable employee. Reject missing details or duplicates. Advice plus documented holds must equal locked net. No automatic payment submission. |
| PF and ESI registers | Membership and eligibility snapshot, contribution or source month, bases, days, employee and employer shares, EPS, EDLI, admin totals and adjustment references. |
| PT and LWF registers | State, slab and exemption basis, applicable month, reference-date eligibility, employee deductions and employer liability. |
| Form 138 preparation | Employer/TAN, employee reference, payment and deduction dates, quarterly taxable payments, TDS, deposit/challan allocation, reconciliation and applicable annual salary detail. [Official Form 138 note](https://www.incometaxindia.gov.in/documents/d/guest/fn-138). |
| Form 130 preparation | Employer and employee particulars, annual salary breakdown, previous employer, exemptions, deductions, regime, tax, relief, credits and TDS deposited. Reconcile with quarterly data. [Official Form 130 FAQ](https://www.incometaxindia.gov.in/documents/d/guest/form-130-faqs). |

Reporting data is preparatory. Preserve encrypted identifiers internally and mask ordinary exports. Validate any official submission channel and file schema separately. No filing or certificate issuance is authorised by this document.

After approval, turn P01–P10 into named automated tests asserting each intermediate base, employee and employer line, net amount and rounding result. Add separate negative tests for missing or competing rates, stale inputs, unauthorised reads, duplicate run or arrears inclusion, unclaimed attendance, maker self-approval, locked edits and register mismatches. Reconcile a trial run to owner-approved payroll before production.

**Approval record** · The owner approved version 1 and authorised implementation. See [payroll operations and limits](PAYROLL.md) and [the executable cases](../hrms-backend/tests/Hrms.UnitTests/PayrollTests.cs). This approval does not authorise filing or payment.
