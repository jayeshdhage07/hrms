SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE hr.usp_Dashboard_Read @ActorUserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF NOT EXISTS(SELECT 1 FROM auth.AppUser WHERE UserId=@ActorUserId AND IsActive=1) THROW 50401,'Sign in required.',1;
    DECLARE @Today DATE=DATEADD(MINUTE,330,SYSUTCDATETIME());
    DECLARE @Start DATE=DATEFROMPARTS(YEAR(@Today),MONTH(@Today),1);
    DECLARE @Cards TABLE(Label NVARCHAR(150),Value DECIMAL(18,2),Link VARCHAR(80),Unit VARCHAR(8),Series VARCHAR(20));
    SELECT Code,DataScope INTO #Grants FROM auth.ufn_Grants(@ActorUserId);
    SELECT e.DateOfJoining,e.DateOfExit INTO #Staff FROM hr.Employee e
        JOIN hr.ufn_EmployeeScope(@ActorUserId,'Report.Workforce') g ON g.EmployeeId=e.EmployeeId;
    SELECT z.PayrollRunEmployeeId,z.Net INTO #Pay FROM pay.PayrollRunEmployee z
        JOIN pay.PayrollRun r ON r.PayrollRunId=z.PayrollRunId AND r.Revision=z.Revision
        JOIN hr.ufn_EmployeeScope(@ActorUserId,'Report.Payroll') g ON g.EmployeeId=z.EmployeeId
        WHERE r.State='Locked' AND r.PaymentDate BETWEEN @Start AND @Today;
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code IN ('Report.Payroll','Payroll.Read','Payslip.Read','Settlement.Read'))
        INSERT audit.AuditLog(UserId,Action,EntityName) VALUES(@ActorUserId,'Read','Dashboard.Payroll');
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='User.Manage' AND DataScope='All')
        INSERT @Cards SELECT N'Active accounts',(SELECT COUNT(*) FROM auth.AppUser WHERE IsActive=1),'/access/users','','';
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Role.Manage' AND DataScope='All')
        INSERT @Cards SELECT N'Roles',(SELECT COUNT(*) FROM auth.Role),'/access/roles','','';
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Audit.Read' AND DataScope='All')
        INSERT @Cards SELECT N'Audit events today',(SELECT COUNT(*) FROM audit.AuditLog WHERE OccurredAtUtc>=DATEADD(MINUTE,-330,CONVERT(DATETIME2,@Today))),'/audit/events','','';
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Report.Workforce')
        INSERT @Cards SELECT N'Headcount',(SELECT COUNT(*) FROM #Staff WHERE DateOfJoining<=@Today AND ISNULL(DateOfExit,'99991231')>=@Today),'/reports/headcount','','';
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Report.Workforce')
        INSERT @Cards SELECT N'Joined this month',(SELECT COUNT(*) FROM #Staff WHERE DateOfJoining BETWEEN @Start AND @Today),'/reports/headcount','','';
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Report.Workforce')
        INSERT @Cards SELECT N'Left this month',(SELECT COUNT(*) FROM #Staff WHERE DateOfExit BETWEEN @Start AND DATEADD(DAY,-1,@Today)),'/reports/attrition','','';
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Report.Workforce')
        INSERT @Cards SELECT N'Attrition this month',(SELECT 200.0*SUM(IIF(DateOfExit BETWEEN @Start AND DATEADD(DAY,-1,@Today),1,0))/NULLIF(SUM(IIF(DateOfJoining<@Start AND ISNULL(DateOfExit,'99991231')>=@Start,1,0)+IIF(DateOfJoining<=@Today AND ISNULL(DateOfExit,'99991231')>=@Today,1,0)),0) FROM #Staff),'/reports/attrition','%','';
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Exit.Read')
        INSERT @Cards SELECT N'Open exits',(SELECT COUNT(*) FROM hr.ExitRequest x JOIN hr.ufn_EmployeeScope(@ActorUserId,'Exit.Read') g ON g.EmployeeId=x.EmployeeId WHERE x.Stage IN ('Submitted','Notice')),'/exits','','';
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Exit.Clear')
        INSERT @Cards SELECT N'My pending clearances',(SELECT COUNT(*) FROM hr.ClearanceItem c JOIN hr.ExitRequest x ON x.ExitRequestId=c.ExitRequestId JOIN hr.ufn_EmployeeScope(@ActorUserId,'Exit.Clear') g ON g.EmployeeId=x.EmployeeId WHERE c.AssignedUserId=@ActorUserId AND c.CompletedAtUtc IS NULL AND x.Stage='Notice'),'/exits','','';
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Leave.Approve')
        INSERT @Cards SELECT N'Leave awaiting review',(SELECT COUNT(*) FROM lv.LeaveRequest q JOIN hr.ufn_EmployeeScope(@ActorUserId,'Leave.Approve') g ON g.EmployeeId=q.EmployeeId WHERE q.Status='Pending'),'/leave/approvals','','';
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Payroll.Read' AND DataScope='All')
        INSERT @Cards SELECT N'Payroll awaiting approval',(SELECT COUNT(*) FROM pay.PayrollRun WHERE State='Calculated'),'/payroll/runs','','';
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Settlement.Read' AND DataScope='All')
        INSERT @Cards SELECT N'Settlements for review',(SELECT COUNT(*) FROM pay.FinalSettlement WHERE Stage='Calculated'),'/exits','','';
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Payslip.Read')
        INSERT @Cards SELECT N'Released payslips',(SELECT COUNT(*) FROM pay.Payslip s JOIN pay.PayrollRunEmployee z ON z.PayrollRunEmployeeId=s.PayrollRunEmployeeId JOIN hr.ufn_EmployeeScope(@ActorUserId,'Payslip.Read') g ON g.EmployeeId=z.EmployeeId),'/payslips','','';
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Report.Payroll')
        INSERT @Cards SELECT N'Net payroll',(SELECT ISNULL(SUM(z.Net),0) FROM #Pay z),'/reports/payroll','INR','';
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Report.Payroll')
        INSERT @Cards SELECT N'Salary deductions',(SELECT ISNULL(SUM(l.Amount),0) FROM #Pay z JOIN pay.PayrollLine l ON l.PayrollRunEmployeeId=z.PayrollRunEmployeeId WHERE l.Category='Deduction'),'/reports/payroll','INR','';
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Report.Workforce')
        INSERT @Cards SELECT l.Name,COUNT(*),'/reports/headcount','','Workforce'
        FROM hr.Employee e JOIN hr.ufn_EmployeeScope(@ActorUserId,'Report.Workforce') g ON g.EmployeeId=e.EmployeeId
        JOIN org.Location l ON l.LocationId=e.LocationId
        WHERE e.DateOfJoining<=@Today AND ISNULL(e.DateOfExit,'99991231')>=@Today GROUP BY l.Name;
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Attendance.Read')
        INSERT @Cards SELECT a.Status,COUNT(*),'/attendance/days','','Attendance'
        FROM hr.ufn_EmployeeScope(@ActorUserId,'Attendance.Read') g CROSS APPLY att.ufn_Day(g.EmployeeId,@Today) a GROUP BY a.Status;
    IF EXISTS(SELECT 1 FROM #Grants WHERE Code='Leave.Read' AND DataScope='Own')
        INSERT @Cards SELECT t.Name,SUM(l.Amount),'/leave/balances','days','Leave'
        FROM lv.LeaveLedger l JOIN lv.LeaveType t ON t.LeaveTypeId=l.LeaveTypeId
        JOIN auth.AppUser u ON u.EmployeeId=l.EmployeeId AND u.UserId=@ActorUserId
        JOIN hr.ufn_EmployeeScope(@ActorUserId,'Leave.Read') g ON g.EmployeeId=l.EmployeeId
        WHERE l.EntryDate<=@Today GROUP BY t.Name;
    SELECT Label,Value,Link,Unit,Series FROM @Cards ORDER BY Series,Label;
END;
GO
