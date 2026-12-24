-- Connection-local fixture. All steps share the caller's transaction.
CREATE PROCEDURE #DemoPayroll @Step VARCHAR(16), @Hash NVARCHAR(500)=NULL,
    @Hr INT=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @Resource NVARCHAR(128)=N'HRMS.Demo.PayrollExit.v1', @Lock INT;
    IF DB_NAME()<>N'HRMS_Dev' OR CONNECTIONPROPERTY('net_transport')<>N'Shared memory' OR @@TRANCOUNT=0
        THROW 51030,'Local development transaction required.',1;
    IF @Step='Begin'
    BEGIN
        EXEC @Lock=sys.sp_getapplock @Resource=@Resource,@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=0;
        IF @Lock<0 THROW 51031,'Demo import in progress.',1;
        IF EXISTS(SELECT 1 FROM audit.AuditLog WHERE Action='DemoSeedCompleted' AND EntityName=@Resource)
        BEGIN
            SELECT CAST(0 AS BIT);
            RETURN;
        END;
        IF NOT EXISTS(SELECT 1 FROM dbo.SchemaVersion WHERE VersionNumber=40)
            OR (SELECT COUNT(DISTINCT EntityName) FROM audit.AuditLog WHERE Action='DemoSeedCompleted'
                AND EntityName IN ('HRMS.Demo.Workforce.v1','HRMS.Demo.Time.v1'))<>2
            THROW 51032,'Apply migrations, workforce and time fixtures first.',1;
        EXEC pay.usp_WriteGuard;
        EXEC att.usp_Period_Guard;
        IF (SELECT COUNT(*) FROM hr.Employee WITH(UPDLOCK,HOLDLOCK))<>50
            OR (SELECT COUNT(*) FROM hr.Employee WHERE EmployeeCode LIKE 'EMP[0-9][0-9][0-9]'
                AND EmployeeCode BETWEEN 'EMP001' AND 'EMP050' AND WorkEmail LIKE '%@hrms.example'
                AND IsDeleted=0 AND DateOfExit IS NULL)<>50
            OR EXISTS(SELECT 1 FROM auth.AppUser WHERE Email='payroll02@hrms.example'
                OR EmployeeId IN (SELECT EmployeeId FROM hr.Employee WHERE EmployeeCode IN ('EMP013','EMP015','EMP016')))
            OR EXISTS(SELECT 1 FROM pay.SalaryComponent) OR EXISTS(SELECT 1 FROM pay.SalaryStructure)
            OR EXISTS(SELECT 1 FROM pay.EmployeeSalary) OR EXISTS(SELECT 1 FROM pay.TaxDeclaration)
            OR EXISTS(SELECT 1 FROM pay.PayrollRun) OR EXISTS(SELECT 1 FROM hr.ExitRequest)
            OR EXISTS(SELECT 1 FROM hr.ExitPolicy WHERE EffectiveFrom>='20260401')
            OR EXISTS(SELECT 1 FROM att.PeriodLock WHERE IsLocked=1)
            OR EXISTS(SELECT 1 FROM att.AttendancePunch WHERE WorkDate BETWEEN '20260601' AND '20260630'
                OR WorkDate BETWEEN '20261101' AND '20261130')
            OR EXISTS(SELECT 1 FROM lv.LeaveRequest WHERE (FromDate<='20260630' AND ToDate>='20260601')
                OR (FromDate<='20261130' AND ToDate>='20261101'))
            THROW 51004,'Unexpected data in demo scope.',1;
        SELECT CAST(1 AS BIT);
        RETURN;
    END;
    IF APPLOCK_MODE('public',@Resource,'Transaction')<>'Exclusive' THROW 51033,'Start fixture first.',1;
    IF @Step='Checker' AND @Hash IS NOT NULL
    BEGIN
        INSERT auth.AppUser(Email,PasswordHash,EmployeeId)
            SELECT 'payroll02@hrms.example',@Hash,EmployeeId FROM hr.Employee WHERE EmployeeCode='EMP013';
        DECLARE @Id INT=SCOPE_IDENTITY();
        INSERT auth.UserRole(UserId,RoleId) SELECT @Id,RoleId FROM auth.Role WHERE Name='PayrollAdmin';
        IF @@ROWCOUNT<>1 THROW 51034,'Missing payroll role.',1;
        INSERT audit.AuditLog(Action,EntityName,EntityId)
            VALUES('DemoCreateUser','auth.AppUser',@Id),('DemoAssignRole','auth.UserRole',@Id);
        RETURN;
    END;
    IF @Step='Attendance' AND @Month IN ('20260601','20261101')
    BEGIN
        DECLARE @Employee INT=0,@Code NVARCHAR(20),@Json NVARCHAR(MAX);
        DECLARE @Imported TABLE(LineNumber INT,Outcome VARCHAR(40));
        WHILE 1=1
        BEGIN
            SELECT @Employee=MIN(EmployeeId) FROM hr.Employee WHERE EmployeeId>@Employee;
            IF @Employee IS NULL BREAK;
            SELECT @Code=EmployeeCode FROM hr.Employee WHERE EmployeeId=@Employee;
            -- One biometric batch per employee, with one intentional November absence.
            ;WITH shifts AS (
                SELECT d.WorkDate,s.StartTime,s.EndTime,s.EndsNextDay,ROW_NUMBER() OVER(ORDER BY d.WorkDate) AS DayNo
                FROM att.ufn_Dates(@Month,EOMONTH(@Month)) d CROSS APPLY att.ufn_Schedule(@Employee,d.WorkDate) s
                WHERE s.IsOff=0 AND s.IsHoliday=0
            )
            SELECT @Json=(SELECT (DayNo-1)*2+v.N AS LineNumber,@Code AS EmployeeCode,
                DATEADD(MINUTE,DATEDIFF(MINUTE,'00:00',v.T)-330+v.Extra,CONVERT(DATETIME2,WorkDate)) AS AtUtc,
                v.Kind AS Direction,'DEMO-PAY' AS DeviceId FROM shifts
                CROSS APPLY (VALUES(1,StartTime,0,'IN'),(2,EndTime,1440*EndsNextDay,'OUT')) v(N,T,Extra,Kind)
                WHERE @Code<>'EMP008' OR @Month<>'20261101' OR DayNo<>1 FOR JSON PATH);
            INSERT @Imported EXEC att.usp_Punch_Import @Hr,@Json,1;
        END;
        IF EXISTS(SELECT 1 FROM @Imported WHERE Outcome<>'Imported') THROW 51035,'Punch import failed.',1;
        RETURN;
    END;
    IF @Step='Complete'
    BEGIN
        IF (SELECT COUNT(*) FROM pay.EmployeeSalary)<>55 OR (SELECT COUNT(*) FROM pay.Payslip)<>95
            OR (SELECT COUNT(*) FROM hr.ExitRequest)<>10 OR (SELECT COUNT(*) FROM pay.FinalSettlement)<>3
            OR (SELECT COUNT(*) FROM att.PeriodLock WHERE PayrollUsed=1)<>2
            THROW 51036,'Unexpected demo counts.',1;
        INSERT audit.AuditLog(Action,EntityName,EntityId) VALUES('DemoSeedCompleted',@Resource,'1');
        RETURN;
    END;
    THROW 51037,'Invalid payroll demo step.',1;
END;
