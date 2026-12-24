# HRMS UI test checklist

## Phase 6 attendance and leave

Use the [time guide](ATTENDANCE-LEAVE.md) for the test logins and example month.

- [ ] As HR, review the three shifts and five location calendars. Check that an overlapping active assignment fails.
- [ ] As an employee, check in and out. Verify times in IST. Confirm that a second check-out is rejected.
- [ ] As HR, preview the example CSV. Check a malformed date, restore the original and import it twice. Confirm the second import reports duplicates.
- [ ] As manager01, review the EMP008 correction and approve or reject it. Confirm the employee can see the decision.
- [ ] Compare a full-day request with a morning request. Check that a conflicting second morning is rejected. Compare intervening weekend charges under the demo Casual and Earned policies.
- [ ] Check the difference between posted balance and available days. Approve a request and have its owner cancel it. Verify that both the original debit and the reversal are visible.
- [ ] Select a day in the team calendar and check the scoped list. Confirm that reasons and balances are absent.
- [ ] In a disposable test month, resolve exceptions and close the month. Verify that leave spanning the month boundary is blocked. Reopen with a reason before payroll claims it.

## Phase 5.1 workforce

Start with [HRAdmin sign-in](DEMO-DATA.md#sign-in). Use synthetic data only. Run the read checks before changing records. Example totals describe the original dataset.

## Browse and compare

- [ ] Open **Employees**. Verify 50 results. Move between pages, sort by name in both directions, then search for `EMP011`. Expect one match.
- [ ] Open **Employment history** on EMP011. Expect two assignments, with a transfer from Mumbai to Pune. EMP008 has one assignment.
- [ ] Open **Bank** and **Statutory** on EMP011. Check the masked values end in `0011`. Look at a date before joining and confirm there is no record for that period.
- [ ] Open **Documents** on EMP008. Download the welcome letter and onboarding note. Both should open as PDFs bearing the employee code.
- [ ] Check **Locations**, **Departments** and **Designations** for 5, 10 and 20 rows respectively. Search and sort each list.
- [ ] Sign out between accounts. As `employee01`, verify that only EMP008 appears, **My profile** opens it, and only the welcome letter appears in **Documents**.
- [ ] As `manager02`, expect eight directory entries including EMP003 and EMP013. EMP019 reports to EMP013 and should be absent. Check that EMP013's bank details are unavailable to the manager.
- [ ] As `payroll`, check that protected details are readable and employee edits are unavailable.

## Make changes as HRAdmin

- [ ] Create an unused department with a unique code, rename it, then clear **Active** and save. Keep the original departments available for assignments.
- [ ] Add a fictional employee with a new code and a unique address ending in `@hrms.example`. Pick an existing manager. Save and find the new record by code.
- [ ] Edit the new employee's reporting manager or location using a later effective date no later than today. Reopen the history and confirm the new assignment.
- [ ] Edit the bank name on EMP011, leaving the account number blank. Reload and check the masked suffix is unchanged.
- [ ] Upload a synthetic, redacted file, download it and retire only that upload. Confirm it disappears from the active list.
- [ ] Test stale updates in two tabs. Save an edit in the first, then try to save an older copy in the second. Reload before retrying.
- [ ] **Run last if you want a persistent deletion.** Open EMP050, choose **Retire employee**, then **Confirm retirement**. The record leaves the directory and its history is retained. The directory count decreases by one. The seed runner preserves this change. You can instead retire the new employee if you want to keep all 50 originals.

## Phase 8 · Disposable trial accounts only

- [ ] Compare dashboards as SuperAdmin, HR, payroll, manager and employee. Check the manager's team records and verify salary data is hidden from HR and managers.
- [ ] Configure an earned leave policy. Submit and withdraw a resignation, then submit a second request. Accept as HR with eligible owners and confirm that only assigned users can complete tasks.
- [ ] Follow the [settlement trial](EXITS-AND-REPORTS.md) after the confirmed last day. Verify login is denied. Check that a pending clearance blocks calculation.
- [ ] Compare the statement to the final payroll result and earned leave credit. Approve with an independent account, publish once and verify the PDF and receipt-based closure.
- [ ] Filter each report, compare all matching CSV rows and check spreadsheet-like labels display as text. Confirm managers lack export permission.
- [ ] Inspect audit events with a date and actor filter. Verify protected data and raw event details stay hidden.
