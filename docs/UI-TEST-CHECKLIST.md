# HRMS UI test checklist

## Optional Auth0 profile

1. Open [HRMS sign-in](https://localhost:4200/auth/login) in a fresh browser session. Check **Continue with Auth0** and **Sign up with Auth0** separately. Use only an authorized test account.
2. After Universal Login, verify the callback completes at the registered origin and the browser lands at `/auth/login` without callback parameters. Check the profile and **Sign out of Auth0**. Do not share callback URLs, tokens or profile screenshots.
3. An Auth0-only session must not open `/dashboard` or grant employee access. Sign out of Auth0 and check the return to the HRMS site. If sign-in is cancelled or fails, verify the HRMS password form remains usable.
4. Check HRMS login and MFA separately. The Auth0 buttons should be absent during authenticator verification, password reset and privileged reauthentication.

## Phase 9 security and privacy

1. Use an unenrolled synthetic account. Open the privacy notice from sign-in. Confirm the QR appears with a five-minute timer and the manual key is hidden. Scan with **Google Authenticator → + → Scan a QR code** on Android. Confirm the HRMS entry shows the correct account. Verify a six-digit code and store recovery codes securely. On the next sign-in confirm the QR is absent, try a recovery code once and verify reuse is rejected. Use a fresh authenticator code to sign in again.
2. Under **My privacy requests**, submit a correction. A different employee must see only their own cases. The officer queue requires `Privacy.Manage` with All scope. Use a different officer to review a personal request.
3. Record a retention review with an approved date, put it on hold and confirm that completion is unavailable. Do not erase any data. For an incident drill use an isolated test environment and follow [the runbook](PRIVACY.md).
4. Verify that sensitive changes after the recent-login window require a new sign-in. Try a reviewed sample PDF and confirm the downloaded image-only version opens. Compare report pages with the matching CSV.
5. Sign out, reload and confirm the protected page requires sign-in.

## Phase 8.1 payroll and exit demo

Use the [demo credentials](DEMO-DATA.md#payroll-and-exits). Start with the read checks. The actions below change the demo permanently and the seeder preserves your edits.

- [ ] As `employee01`, open [Payslips](https://localhost:4200/payslips). Download the June and November 2026 PDFs for EMP008. Compare them with the November unpaid day. As `employee02`, check EMP009's arrears.
- [ ] As `payroll`, open [Payroll runs](https://localhost:4200/payroll/runs). Export bank advice, PF, ESI, PT, LWF and Forms 138 and 130 from June. Check **Approve** is unavailable to the preparer.
- [ ] As `hradmin`, set the report dates to 1–30 November 2026. Check headcount, five departures, attendance and CSV downloads. As `payroll`, check 40 locked November payroll results before changing any runs. Compare dashboard cards between roles. As SuperAdmin, inspect audit events for the reports.
- [ ] As `payroll02`, open [Exits](https://localhost:4200/exits). Inspect FN003 awaiting settlement approval, FN004 locked and ready to publish, and FN005 closed with a published statement. Compare the leave credit, gratuity, notice shortfall and recoveries. As `manager01`, check the pending reporting manager clearance on FN001. HR owns FN001 IT and FN002 Finance.
- [ ] As `hradmin`, inspect EMP010 and EMP011 submitted, EMP012 withdrawn and EMP015 and EMP016 serving notice. As `employee02`, submit a new resignation and withdraw it before HR accepts.

### Finish the three November runs in order

1. As `payroll02`, lock the **Approved** group EMP036–040. Verify EMP050's submitted declaration under [Declarations](https://localhost:4200/payroll/declarations) and provide a review note.
2. As `payroll`, **Recalculate** the **Calculated** group EMP041–045. Locking another group changes the month's employer charges and makes an earlier calculation stale. As `payroll02`, approve and lock the new revision.
3. As `payroll`, calculate the **Draft** group EMP046–050. As `payroll02`, approve and lock. Choose **Release payslips** on each newly locked run to publish its PDFs.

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

- [ ] Open **Employees**. Expect 50 initial rows or 55 after adding the five historical leavers. Move between pages, sort by name in both directions, then search for `EMP011`. Expect one match.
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
- [ ] **Run last if you want a persistent deletion.** Retire the newly created fictional employee and confirm the count decreases by one. Keep EMP050 for the November payroll and tax declaration exercise.

## Phase 8 · Disposable trial accounts only

- [ ] Compare dashboards as SuperAdmin, HR, payroll, manager and employee. Check the manager's team records and verify salary data is hidden from HR and managers.
- [ ] Configure an earned leave policy. Submit and withdraw a resignation, then submit a second request. Accept as HR with eligible owners and confirm that only assigned users can complete tasks.
- [ ] Follow the [settlement trial](EXITS-AND-REPORTS.md) after the confirmed last day. Verify login is denied. Check that a pending clearance blocks calculation.
- [ ] Compare the statement to the final payroll result and earned leave credit. Approve with an independent account, publish once and verify the PDF and receipt-based closure.
- [ ] Filter each report, compare all matching CSV rows and check spreadsheet-like labels display as text. Confirm managers lack export permission.
- [ ] Inspect audit events with a date and actor filter. Verify protected data and raw event details stay hidden.
