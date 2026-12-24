-- Local read-only summary. A rerun after UI edits may show different active counts.
SET NOCOUNT ON;
IF DB_NAME() <> N'HRMS_Dev' THROW 51020, 'Expected development database.', 1;
IF NOT EXISTS (SELECT 1 FROM audit.AuditLog WHERE Action = N'DemoSeedCompleted' AND EntityName = N'HRMS.Demo.Workforce.v1')
    THROW 51021, 'Import has not completed.', 1;

SELECT (SELECT COUNT(*) FROM org.Company) Companies, (SELECT COUNT(*) FROM org.Location) Locations,
    (SELECT COUNT(*) FROM org.Department) Departments, (SELECT COUNT(*) FROM org.Designation) Designations,
    (SELECT COUNT(*) FROM org.Grade) Grades, (SELECT COUNT(*) FROM org.Shift) Shifts,
    (SELECT COUNT(*) FROM org.ShiftAssignment) ShiftAssignments;
SELECT COUNT(*) Employees, COUNT(CASE WHEN IsDeleted = 0 THEN 1 END) DirectoryRows,
    COUNT(CASE WHEN IsDeleted = 0 AND (DateOfExit IS NULL OR DateOfExit >= CONVERT(DATE,DATEADD(MINUTE,330,SYSUTCDATETIME())))
        AND DateOfJoining<=CONVERT(DATE,DATEADD(MINUTE,330,SYSUTCDATETIME())) THEN 1 END) CurrentStaff,
    (SELECT COUNT(*) FROM hr.EmployeeBank) BankRecords, (SELECT COUNT(*) FROM hr.EmployeeStatutory) Statutory,
    (SELECT COUNT(*) FROM hr.EmployeeDocument) Documents,
    (SELECT COUNT(*) FROM hr.EmployeeDocument WHERE IsDeleted = 0) AvailableDocuments,
    (SELECT COUNT(*) FROM hr.EmploymentHistory) HistoryRows FROM hr.Employee;
SELECT (SELECT COUNT(*) FROM auth.AppUser) Accounts, (SELECT COUNT(*) FROM auth.UserRole) RoleLinks,
    (SELECT COUNT(*) FROM dbo.SchemaVersion) Migrations, (SELECT COUNT(*) FROM pay.StatutoryRate) StatutoryRates,
    (SELECT COUNT(*) FROM audit.AuditLog WHERE Action = 'DemoSeedCompleted') SeedCompletions;
SELECT r.Name AS RoleName, COUNT(*) AS LinkedDemoAccounts
FROM auth.AppUser AS u JOIN auth.UserRole AS ur ON ur.UserId = u.UserId
JOIN auth.Role AS r ON r.RoleId = ur.RoleId WHERE u.Email LIKE N'%@hrms.example' AND u.EmployeeId IS NOT NULL
GROUP BY r.Name ORDER BY r.Name;

IF OBJECT_ID(N'pay.PayrollRun',N'U') IS NOT NULL
    SELECT (SELECT COUNT(*) FROM pay.PayrollPolicy WHERE IsVerified=1) VerifiedPolicies,
        (SELECT COUNT(*) FROM pay.EmployeeSalary) Assignments,
        (SELECT COUNT(*) FROM pay.TaxDeclaration) Declarations,
        (SELECT COUNT(*) FROM pay.PayrollRun) PayrollRuns,
        (SELECT COUNT(*) FROM pay.Payslip) ReleasedPayslips,
        (SELECT COUNT(*) FROM att.PeriodLock WHERE PayrollUsed=1) ClaimedMonths;

IF OBJECT_ID(N'pay.FinalSettlement',N'U') IS NOT NULL
    SELECT (SELECT COUNT(*) FROM hr.ExitRequest) ExitRequests,
        (SELECT COUNT(*) FROM hr.ClearanceItem) ClearanceItems,
        (SELECT COUNT(*) FROM pay.FinalSettlement) Settlements,
        (SELECT COUNT(*) FROM pay.GratuityRule WHERE Verified=1) VerifiedGratuityRules,
        (SELECT COUNT(*) FROM auth.AppUser WHERE IsActive=1) ActiveAccounts;

IF EXISTS(SELECT 1 FROM audit.AuditLog WHERE Action='DemoSeedCompleted' AND EntityName='HRMS.Demo.PayrollExit.v1')
BEGIN
    SELECT r.PayrollRunId AS RunId, r.MonthStart, r.State, COUNT(*) AS Members,
        COUNT(s.PayslipId) AS Published, IIF(r.ApprovedBy<>r.CreatedBy,1,0) AS IndependentApproval
    FROM pay.PayrollRun r JOIN pay.RunMember m ON m.PayrollRunId=r.PayrollRunId
    LEFT JOIN pay.PayrollRunEmployee z ON z.PayrollRunId=r.PayrollRunId AND z.Revision=r.Revision AND z.EmployeeId=m.EmployeeId
    LEFT JOIN pay.Payslip s ON s.PayrollRunEmployeeId=z.PayrollRunEmployeeId
    GROUP BY r.PayrollRunId,r.MonthStart,r.State,r.ApprovedBy,r.CreatedBy ORDER BY r.PayrollRunId;
    SELECT Regime,Status,COUNT(*) AS Declarations FROM pay.TaxDeclaration GROUP BY Regime,Status;
    SELECT x.Stage AS ExitStage,COALESCE(s.Stage,'-') AS Settlement,COUNT(*) AS Cases
    FROM hr.ExitRequest x LEFT JOIN pay.FinalSettlement s ON s.ExitRequestId=x.ExitRequestId AND s.Stage<>'Withdrawn'
    GROUP BY x.Stage,s.Stage;
    SELECT (SELECT COUNT(*) FROM hr.ClearanceItem WHERE CompletedAtUtc IS NULL) PendingTasks,
        (SELECT COUNT(*) FROM pay.SalaryStructure) SalaryBands,
        (SELECT COUNT(*) FROM pay.SalaryComponent) Components,
        (SELECT COUNT(*) FROM att.AttendancePunch WHERE DeviceId='DEMO-PAY') ImportedPunches;
END;
