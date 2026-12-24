SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('att.AttendancePunch') AND name='IX_Punch_Order')
    CREATE INDEX IX_Punch_Order ON att.AttendancePunch(EmployeeId,WorkDate,AtUtc,AttendancePunchId) INCLUDE(Direction,Source);
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('audit.AuditLog') AND name='IX_Audit_Occurred')
    CREATE INDEX IX_Audit_Occurred ON audit.AuditLog(OccurredAtUtc DESC,AuditLogId DESC) INCLUDE(UserId,Action,EntityName,EntityId);
IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('audit.AuditLog') AND name='IX_Audit_User')
    CREATE INDEX IX_Audit_User ON audit.AuditLog(UserId,OccurredAtUtc DESC,AuditLogId DESC) INCLUDE(Action,EntityName,EntityId);
GO
CREATE OR ALTER PROCEDURE att.usp_Day_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Attendance.Read', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    IF @Month IS NULL OR DAY(@Month)<>1 THROW 50409, 'Month required.', 1;

    DECLARE @Period INT=(SELECT PeriodLockId FROM att.PeriodLock WHERE MonthStart=@Month AND IsLocked=1);
    IF @Period IS NOT NULL
    BEGIN
        SELECT a.EmployeeId,e.EmployeeCode,a.WorkDate,a.ShiftName,a.InUtc,a.OutUtc,a.WorkedMinutes,a.LeaveDays,a.Status
        INTO #Closed
        FROM att.AttendanceDay a JOIN hr.Employee e ON a.EmployeeId=e.EmployeeId
        JOIN hr.ufn_EmployeeScope(@ActorUserId,'Attendance.Read') s ON e.EmployeeId=s.EmployeeId
        WHERE a.PeriodLockId=@Period AND a.WorkDate BETWEEN @Month AND EOMONTH(@Month)
          AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode+' '+a.Status)>0);
        SELECT COUNT(*) FROM #Closed;
        SELECT *,CONVERT(BIT,1) AS IsLocked FROM #Closed ORDER BY WorkDate DESC,EmployeeCode
            OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
        RETURN;
    END;
    -- The open-day function returns one row per active employment date. Status searches must run before paging.
    IF @Search IS NULL
    BEGIN
        SELECT e.EmployeeId,e.EmployeeCode,d.WorkDate INTO #Eligible
        FROM hr.ufn_EmployeeScope(@ActorUserId,'Attendance.Read') s JOIN hr.Employee e ON s.EmployeeId=e.EmployeeId
        CROSS JOIN att.ufn_Dates(@Month,EOMONTH(@Month)) d
        WHERE e.IsDeleted=0 AND d.WorkDate BETWEEN e.DateOfJoining AND ISNULL(e.DateOfExit,'99991231');
        SELECT COUNT(*) FROM #Eligible;
        SELECT * INTO #Page FROM #Eligible ORDER BY WorkDate DESC,EmployeeCode
            OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
        SELECT p.EmployeeId,p.EmployeeCode,p.WorkDate,a.ShiftName,a.InUtc,a.OutUtc,a.WorkedMinutes,a.LeaveDays,
            a.Status,CONVERT(BIT,0) AS IsLocked FROM #Page p CROSS APPLY att.ufn_Day(p.EmployeeId,p.WorkDate) a
            ORDER BY p.WorkDate DESC,p.EmployeeCode;
        RETURN;
    END;
    SELECT e.EmployeeId, e.EmployeeCode, d.WorkDate, f.ShiftName, f.InUtc, f.OutUtc, f.WorkedMinutes, f.LeaveDays, f.Status, CONVERT(BIT,0) IsLocked, ROW_NUMBER() OVER (ORDER BY d.WorkDate DESC,e.EmployeeCode) AS Seq
    INTO #Rows
    FROM hr.ufn_EmployeeScope(@ActorUserId,'Attendance.Read') s JOIN hr.Employee e ON s.EmployeeId=e.EmployeeId
    CROSS JOIN att.ufn_Dates(@Month,EOMONTH(@Month)) d
    CROSS APPLY att.ufn_Day(e.EmployeeId,d.WorkDate) f
    WHERE f.Status IS NOT NULL
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode+' '+f.Status)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT EmployeeId, EmployeeCode, WorkDate, ShiftName, InUtc, OutUtc, WorkedMinutes, LeaveDays, Status, IsLocked
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE att.usp_Period_Lock
    @ActorUserId INT, @Month DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC att.usp_Period_Guard @Month;
        EXEC auth.usp_Access_Require @ActorUserId,'Attendance.Manage';
        IF DAY(@Month)<>1 OR EOMONTH(@Month)>=CONVERT(DATE,DATEADD(MINUTE,330,SYSUTCDATETIME()))
            THROW 50409, 'Complete month required.', 1;
        IF EXISTS (SELECT 1 FROM att.RegularizationRequest WHERE Status='Pending' AND WorkDate BETWEEN @Month AND EOMONTH(@Month))
            OR EXISTS(SELECT 1 FROM lv.LeaveRequest WHERE Status='Pending' AND FromDate<=EOMONTH(@Month) AND ToDate>=@Month)
            THROW 50409, 'Resolve pending approvals first.', 1;
        INSERT att.PeriodLock(MonthStart,IsLocked,PayrollUsed,CreatedBy) VALUES(@Month,1,0,@ActorUserId);
        DECLARE @Id INT=SCOPE_IDENTITY();
        SELECT a.EmployeeId,d.WorkDate,a.LocationId,a.ShiftId,a.ShiftName,a.StartTime,a.EndTime,a.IsOff,a.IsHoliday,
            a.InUtc,a.OutUtc,a.WorkedMinutes,a.LeaveDays,a.Status INTO #Month
        FROM hr.Employee e WITH(HOLDLOCK) CROSS JOIN att.ufn_Dates(@Month,EOMONTH(@Month)) d
        CROSS APPLY att.ufn_Day(e.EmployeeId,d.WorkDate) a
        WHERE e.IsDeleted=0 AND e.DateOfJoining<=EOMONTH(@Month) AND (e.DateOfExit IS NULL OR e.DateOfExit>=@Month)
          AND d.WorkDate BETWEEN e.DateOfJoining AND ISNULL(e.DateOfExit,'99991231');
        IF NOT EXISTS(SELECT 1 FROM #Month) OR EXISTS(SELECT 1 FROM #Month WHERE Status IN
            ('Missing punch','Source conflict','Leave conflict','Unconfigured','Scheduled'))
            THROW 50409, 'Resolve attendance exceptions first.', 1;
        INSERT att.AttendanceDay(EmployeeId,WorkDate,LocationId,ShiftId,ShiftName,StartTime,EndTime,IsOff,IsHoliday,
            InUtc,OutUtc,WorkedMinutes,LeaveDays,Status,PeriodLockId,CreatedBy)
        SELECT EmployeeId,WorkDate,LocationId,ShiftId,ShiftName,StartTime,EndTime,IsOff,IsHoliday,
            InUtc,OutUtc,WorkedMinutes,LeaveDays,Status,@Id,@ActorUserId FROM #Month;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId)
        SELECT @ActorUserId,'Snapshot','att.AttendanceDay',AttendanceDayId FROM att.AttendanceDay WHERE PeriodLockId=@Id;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Lock','att.PeriodLock',@Id);
        SELECT PeriodLockId,RowVer FROM att.PeriodLock WHERE PeriodLockId=@Id;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
-- Empty correlated JSON subqueries can return NULL. Preserve the array contract even on days without leave.
CREATE OR ALTER PROCEDURE pay.usp_Run_Source
    @ActorUserId INT,@Id INT,@RowVer BINARY(8),@Purpose VARCHAR(10),@Payload NVARCHAR(MAX) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC pay.usp_WriteGuard;
    DECLARE @Permission NVARCHAR(100)=IIF(@Purpose='Calculate','Payroll.Prepare','Payroll.Approve');
    EXEC auth.usp_Access_Require @ActorUserId,@Permission;
    DECLARE @Month DATE,@Paid DATE,@State VARCHAR(12),@Period INT,@Yr INT;
    SELECT @Month=MonthStart,@Paid=PaymentDate,@State=State,@Period=PeriodLockId
    FROM pay.PayrollRun WITH(UPDLOCK,HOLDLOCK) WHERE PayrollRunId=@Id AND RowVer=@RowVer;
    IF @Month IS NULL OR @State='Locked' OR @Purpose NOT IN ('Calculate','Approve','Lock')
        OR (@Purpose='Calculate' AND @State='Approved') OR (@Purpose='Approve' AND @State<>'Calculated')
        OR (@Purpose='Lock' AND @State<>'Approved') THROW 50409,'Payroll state changed.',1;
    IF @Purpose='Calculate'
    BEGIN
        IF NOT EXISTS(SELECT 1 FROM att.PeriodLock WITH(HOLDLOCK) WHERE MonthStart=@Month AND IsLocked=1)
            THROW 50409,'Lock required before payroll.',1;
        DECLARE @Claim TABLE(Id INT);
        INSERT @Claim EXEC att.usp_Period_Claim @ActorUserId,@Month;
        SELECT @Period=Id FROM @Claim;
    END;
    IF NOT EXISTS(SELECT 1 FROM att.PeriodLock WHERE PeriodLockId=@Period AND IsLocked=1 AND PayrollUsed=1)
        THROW 50409,'Lock required before payroll.',1;
    SET @Yr=YEAR(@Paid)-IIF(MONTH(@Paid)<4,1,0);
    IF EXISTS(SELECT 1 FROM pay.RunMember m WHERE m.PayrollRunId=@Id AND NOT EXISTS(
        SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId,@Permission) s WHERE s.EmployeeId=m.EmployeeId))
        THROW 50403,'Population access denied.',1;
    IF EXISTS(SELECT 1 FROM pay.RunMember m JOIN pay.RunMember x ON m.EmployeeId=x.EmployeeId
        JOIN pay.PayrollRun r ON r.PayrollRunId=x.PayrollRunId WHERE m.PayrollRunId=@Id
        AND ((x.MonthStart<@Month AND r.State<>'Locked') OR (x.MonthStart>@Month AND r.State='Locked')))
        THROW 50409,'Process payroll in month order.',1;
    IF (SELECT COUNT(*) FROM pay.PayrollPolicy WITH(HOLDLOCK) WHERE @Paid BETWEEN EffectiveFrom AND EffectiveTo
        AND @Month BETWEEN EffectiveFrom AND EffectiveTo)<>1 THROW 50409,'Missing or competing payroll policy.',1;
    -- Keep coverage by work month separate from tax totals by payment date.
    SELECT z.EmployeeId,r.MonthStart,r.PaymentDate,z.TaxablePay,z.Tds,z.Pt,
        CONVERT(BIT,IIF(JSON_VALUE(z.Result,'$.Postings[0].Current.Covered')='true',1,0)) Covered
    INTO #PriorRun
    FROM pay.RunMember m JOIN pay.PayrollRunEmployee z ON m.EmployeeId=z.EmployeeId
    JOIN pay.PayrollRun r ON r.PayrollRunId=z.PayrollRunId AND r.Revision=z.Revision
    WHERE m.PayrollRunId=@Id AND r.State='Locked' AND
      ((r.MonthStart>=DATEFROMPARTS(@Yr,4,1) AND r.MonthStart<@Month)
        OR r.PaymentDate BETWEEN DATEFROMPARTS(@Yr,4,1) AND @Paid);
    CREATE CLUSTERED INDEX IX_PriorRun ON #PriorRun(EmployeeId,MonthStart);
    SELECT @Payload=(SELECT @Month AS Month,@Paid AS PaymentDate,@Period AS PeriodId,@Yr AS TaxYear,
        p.PayrollPolicyId AS PolicyId,p.IsVerified,JSON_QUERY(p.Rules) AS Policy,
        (SELECT LegalName FROM org.Company WITH(HOLDLOCK)) Employer,
        (SELECT ISNULL(SUM(AdminCharge),0) FROM pay.PayrollRun WHERE State='Locked' AND MonthStart=@Month) AdminPaid,
        (SELECT ISNULL(SUM(CONVERT(DECIMAL(18,2),JSON_VALUE(a.Result,'$.AdminBase'))),0)
            FROM pay.PayrollRunEmployee a JOIN pay.PayrollRun b ON a.PayrollRunId=b.PayrollRunId AND b.Revision=a.Revision
            WHERE b.State='Locked' AND b.MonthStart=@Month) PriorBase,
        JSON_QUERY(ISNULL((SELECT StatutoryRateId AS Id,RuleCode AS Code,StateCode AS State,Gender,SlabFrom AS LowerBound,SlabTo AS UpperBound,
            ApplicableMonth AS SpecialMonth,EmployeeAmount,EmployerAmount,EmployeePercent,EmployerPercent,WageCeiling,
            EffectiveFrom AS Starts,EffectiveTo AS Ends,RowVer FROM pay.StatutoryRate WITH(HOLDLOCK)
            WHERE EffectiveFrom<=EOMONTH(@Month) AND ISNULL(EffectiveTo,'99991231')>=@Month
            AND RuleCode IN ('PF','ESI','PT','LWF') ORDER BY StatutoryRateId FOR JSON PATH),N'[]')) AS Rates,
        (SELECT e.EmployeeId,e.EmployeeCode,e.Gender,e.DateOfJoining AS Joined,e.DateOfExit AS Exited,
            @Yr+1-YEAR(e.DateOfBirth)-IIF(MONTH(e.DateOfBirth)>3,1,0) AS Age,
            JSON_QUERY(ISNULL((SELECT r.MonthStart AS Month FROM #PriorRun r
                WHERE r.EmployeeId=e.EmployeeId AND r.MonthStart<@Month AND r.MonthStart>=DATEFROMPARTS(@Yr,4,1)
                AND r.Covered=1 ORDER BY r.MonthStart FOR JSON PATH),N'[]')) AS CoverageHistory,
            e.RowVer AS EmployeeVersion,m.ConfirmedUnpaid,m.Resolution,
            JSON_QUERY(ISNULL((SELECT s.EmployeeSalaryId AS Id,s.EffectiveFrom AS Starts,s.EffectiveTo AS Ends,s.PfMode,s.Pension,s.Vpf,
                s.EsiMode,s.Disability,s.ExemptEmployee,s.ExemptEmployer,s.Lwf,s.PtExempt,s.RowVer,
                JSON_QUERY(ISNULL((SELECT c.SalaryComponentId AS Id,c.Code,c.Name,c.Kind,c.Taxable,c.PtIncluded,c.Prorate,l.BaseId,l.Amount
                 FROM pay.StructureComponent l JOIN pay.SalaryComponent c ON c.SalaryComponentId=l.SalaryComponentId
                 WHERE l.SalaryStructureId=s.SalaryStructureId ORDER BY c.SalaryComponentId FOR JSON PATH),N'[]')) AS Parts
             FROM pay.EmployeeSalary s WHERE s.EmployeeId=e.EmployeeId AND s.EffectiveFrom<=EOMONTH(@Month)
             AND ISNULL(s.EffectiveTo,'99991231')>=@Month ORDER BY s.EffectiveFrom FOR JSON PATH),N'[]')) AS Salaries,
            JSON_QUERY(ISNULL((SELECT a.WorkDate AS [Date],a.Status,a.IsOff,a.IsHoliday,a.LeaveDays,a.LocationId,a.ShiftId,l.StateCode AS State,
                JSON_QUERY(ISNULL((SELECT d.Slots,d.Units,q.LeaveRequestId,t.IsPaid,t.LeaveTypeId
                 FROM lv.LeaveDay d JOIN lv.LeaveRequest q ON q.LeaveRequestId=d.LeaveRequestId
                 JOIN lv.LeavePolicy lp ON lp.LeavePolicyId=q.LeavePolicyId JOIN lv.LeaveType t ON t.LeaveTypeId=lp.LeaveTypeId
                 WHERE q.EmployeeId=e.EmployeeId AND q.Status='Approved' AND d.WorkDate=a.WorkDate ORDER BY d.LeaveDayId FOR JSON PATH),N'[]')) AS Leave
             FROM att.AttendanceDay a JOIN org.Location l WITH(HOLDLOCK) ON l.LocationId=a.LocationId
             WHERE a.PeriodLockId=@Period AND a.EmployeeId=e.EmployeeId ORDER BY a.WorkDate FOR JSON PATH),N'[]')) AS Days,
            JSON_QUERY(ISNULL((SELECT TaxDeclarationId AS Id,Regime,Savings,OtherDeductions,Exemptions,PreviousIncome,PreviousTds,
                OtherIncome,Relief,AnnualPt,FutureSalary,Status,RowVer FROM pay.TaxDeclaration
                WHERE EmployeeId=e.EmployeeId AND TaxYear=@Yr AND Status IN ('Submitted','Verified') ORDER BY TaxDeclarationId FOR JSON PATH),N'[]')) AS Declarations,
            (SELECT ISNULL(SUM(h.TaxablePay),0) AS Income,ISNULL(SUM(h.Tds),0) AS Tax,ISNULL(SUM(h.Pt),0) AS Pt
             FROM #PriorRun h WHERE h.EmployeeId=e.EmployeeId
             AND h.PaymentDate BETWEEN DATEFROMPARTS(@Yr,4,1) AND @Paid
             FOR JSON PATH) AS Prior,
            JSON_QUERY(ISNULL((SELECT b.EmployeeBankId AS Id,b.KeyVersion,b.AccountCiphertext,b.RowVer FROM hr.EmployeeBank b WITH(HOLDLOCK)
             WHERE b.EmployeeId=e.EmployeeId AND @Paid BETWEEN b.EffectiveFrom AND ISNULL(b.EffectiveTo,'99991231') ORDER BY b.EmployeeBankId FOR JSON PATH),N'[]')) AS Banks,
            JSON_QUERY(ISNULL((SELECT h.EmployeeStatutoryId AS Id,h.KeyVersion,h.PanCiphertext,h.UanCiphertext,h.EsiCiphertext,h.RowVer
             FROM hr.EmployeeStatutory h WITH(HOLDLOCK) WHERE h.EmployeeId=e.EmployeeId AND @Paid BETWEEN h.EffectiveFrom AND ISNULL(h.EffectiveTo,'99991231')
             ORDER BY h.EmployeeStatutoryId FOR JSON PATH),N'[]')) AS Identities,
            JSON_QUERY(ISNULL((SELECT j.SourceResultId,j.Reference,j.Amount,j.RecoveryApproved,r.MonthStart AS SourceMonth,
                JSON_QUERY(z.Result,'$.Basis') AS Original
             FROM pay.PayrollAdjustment j JOIN pay.PayrollRunEmployee z ON z.PayrollRunEmployeeId=j.SourceResultId
             JOIN pay.PayrollRun r ON r.PayrollRunId=z.PayrollRunId
             WHERE j.EmployeeId=e.EmployeeId AND j.PayrollRunId=@Id ORDER BY j.SourceResultId FOR JSON PATH),N'[]')) AS Adjustments
        FROM pay.RunMember m JOIN hr.Employee e WITH(HOLDLOCK) ON e.EmployeeId=m.EmployeeId
        WHERE m.PayrollRunId=@Id ORDER BY e.EmployeeId FOR JSON PATH) AS People
        FROM pay.PayrollPolicy p WHERE @Paid BETWEEN p.EffectiveFrom AND p.EffectiveTo AND @Month BETWEEN p.EffectiveFrom AND p.EffectiveTo
        FOR JSON PATH,WITHOUT_ARRAY_WRAPPER);
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId)
    SELECT @ActorUserId,'ReadPayrollInputs','hr.Employee',EmployeeId FROM pay.RunMember WHERE PayrollRunId=@Id;
END;
GO
-- Source must be fetched and written inside the same trusted API transaction.
CREATE OR ALTER PROCEDURE pay.usp_Run_Calculate
    @ActorUserId INT,@Id INT,@RowVer BINARY(8),@Inputs NVARCHAR(MAX),@Results NVARCHAR(MAX),@AdminCharge DECIMAL(18,2)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @@TRANCOUNT=0 THROW 50409,'Expected transaction.',1;
    BEGIN TRY
        DECLARE @Current NVARCHAR(MAX),@Revision INT;
        EXEC pay.usp_Run_Source @ActorUserId,@Id,@RowVer,'Calculate',@Current OUTPUT;
        IF @Current IS NULL OR @Inputs IS NULL OR @Current COLLATE Latin1_General_100_BIN2<>@Inputs
            THROW 50409,'Payroll input changed.',1;
        SELECT @Revision=Revision+1 FROM pay.PayrollRun WHERE PayrollRunId=@Id;
        INSERT pay.RunSnapshot(PayrollRunId,Revision,Payload,AdminCharge,CreatedBy)
        VALUES(@Id,@Revision,@Inputs,@AdminCharge,@ActorUserId);
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Create','pay.RunSnapshot',SCOPE_IDENTITY());
        SELECT CONVERT(INT,JSON_VALUE(value,'$.EmployeeId')) EmployeeId,value
        INTO #PersonInput FROM OPENJSON(@Inputs,'$.People');
        CREATE UNIQUE CLUSTERED INDEX IX_PersonInput ON #PersonInput(EmployeeId);
        INSERT pay.PayrollRunEmployee(PayrollRunId,EmployeeId,Revision,Gross,Net,TaxablePay,Tds,Pt,Inputs,Result,CreatedBy)
        SELECT @Id,m.EmployeeId,@Revision,x.Gross,x.Net,x.TaxablePay,x.Tds,x.Pt,j.value,y.value,@ActorUserId
        FROM OPENJSON(@Results) y CROSS APPLY OPENJSON(y.value) WITH(EmployeeId INT,Gross DECIMAL(18,2),
            Net DECIMAL(18,2),TaxablePay DECIMAL(18,2),Tds DECIMAL(18,2),Pt DECIMAL(18,2)) x
        JOIN pay.RunMember m ON m.EmployeeId=x.EmployeeId AND m.PayrollRunId=@Id
        JOIN #PersonInput j ON j.EmployeeId=m.EmployeeId;
        IF @@ROWCOUNT<>(SELECT COUNT(*) FROM pay.RunMember WHERE PayrollRunId=@Id)
            THROW 50409,'Payroll population mismatch.',1;
        INSERT pay.PayrollLine(PayrollRunEmployeeId,Category,Code,Amount,SourceMonth,CreatedBy)
        SELECT z.PayrollRunEmployeeId,l.Category,l.Code,l.Amount,l.SourceMonth,@ActorUserId
        FROM pay.PayrollRunEmployee z CROSS APPLY OPENJSON(z.Result,'$.Lines') WITH
            (Category VARCHAR(16),Code VARCHAR(40),Amount DECIMAL(18,2),SourceMonth DATE) l
        WHERE z.PayrollRunId=@Id AND z.Revision=@Revision;
        IF EXISTS(SELECT 1 FROM pay.PayrollRunEmployee z OUTER APPLY (
            SELECT SUM(IIF(l.Category='Earning',l.Amount,0)) Gross,
                SUM(CASE l.Category WHEN 'Earning' THEN l.Amount WHEN 'Reimbursement' THEN l.Amount
                    WHEN 'Deduction' THEN -l.Amount ELSE 0 END) Net
            FROM pay.PayrollLine l WHERE l.PayrollRunEmployeeId=z.PayrollRunEmployeeId) a
            WHERE z.PayrollRunId=@Id AND z.Revision=@Revision AND (a.Gross IS NULL OR a.Gross<>z.Gross OR a.Net<>z.Net))
            THROW 50409,'Unbalanced payroll.',1;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId)
        SELECT @ActorUserId,'Create','pay.PayrollRunEmployee',PayrollRunEmployeeId FROM pay.PayrollRunEmployee
        WHERE PayrollRunId=@Id AND Revision=@Revision;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId)
        SELECT @ActorUserId,'Create','pay.PayrollLine',l.PayrollLineId FROM pay.PayrollLine l
        JOIN pay.PayrollRunEmployee z ON z.PayrollRunEmployeeId=l.PayrollRunEmployeeId WHERE z.PayrollRunId=@Id AND z.Revision=@Revision;
        IF NOT EXISTS(SELECT 1 FROM pay.RunMaker WHERE PayrollRunId=@Id AND UserId=@ActorUserId)
            INSERT pay.RunMaker(PayrollRunId,UserId,CreatedBy) VALUES(@Id,@ActorUserId,@ActorUserId);
        UPDATE pay.PayrollRun SET Revision=@Revision,State='Calculated',PeriodLockId=JSON_VALUE(@Inputs,'$.PeriodId'),
            AdminCharge=@AdminCharge,ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME() WHERE PayrollRunId=@Id;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Calculate','pay.PayrollRun',@Id);
        SELECT PayrollRunId,RowVer FROM pay.PayrollRun WHERE PayrollRunId=@Id;
    END TRY
    BEGIN CATCH
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Output_Read
    @ActorUserId INT,@Id INT,@Kind VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @Permission NVARCHAR(100)=CASE @Kind WHEN 'Pdf' THEN 'Payslip.Read' WHEN 'Bank' THEN 'Payroll.Export' ELSE 'Report.Payroll' END,
        @Start DATE,@End DATE,@Date DATE,@List BIT=IIF(@Kind='Pdf',1,0);
    EXEC auth.usp_Access_Require @ActorUserId,@Permission,@List=@List;
    IF @Kind IN ('Form138','Form130')
    BEGIN
        SELECT @Date=PaymentDate FROM pay.PayrollRun WHERE PayrollRunId=@Id AND State='Locked';
        SET @Start=DATEFROMPARTS(YEAR(@Date)-IIF(MONTH(@Date)<4,1,0),4,1);
        IF @Kind='Form138' SET @Start=DATEADD(QUARTER,DATEDIFF(QUARTER,@Start,@Date),@Start);
        SET @End=DATEADD(MONTH,IIF(@Kind='Form138',3,12),@Start);
    END;
    SELECT TOP(50001) r.PayrollRunId AS RunId,r.MonthStart AS Month,r.PaymentDate,r.Revision,r.AdminCharge,z.EmployeeId,
        JSON_VALUE(z.Inputs,'$.EmployeeCode') EmployeeCode,z.PayrollRunEmployeeId ResultId,z.Result,z.Net,z.Tds,
        d.Challan,d.Deposited
    INTO #Export
    FROM pay.PayrollRunEmployee z JOIN pay.PayrollRun r ON z.PayrollRunId=r.PayrollRunId AND r.Revision=z.Revision
    LEFT JOIN pay.Payslip s ON s.PayrollRunEmployeeId=z.PayrollRunEmployeeId
    LEFT JOIN pay.TaxDeposit d ON d.PayrollRunId=r.PayrollRunId
    JOIN hr.ufn_EmployeeScope(@ActorUserId,@Permission) g ON g.EmployeeId=z.EmployeeId
    WHERE r.State='Locked' AND ((@Kind='Pdf' AND s.PayslipId=@Id)
        OR (@Kind IN ('PF','ESI','PT','LWF','Bank') AND r.PayrollRunId=@Id)
        OR (r.PaymentDate>=@Start AND r.PaymentDate<@End));
    IF (SELECT COUNT_BIG(*) FROM #Export)>50000 OR
        (SELECT SUM(CONVERT(BIGINT,DATALENGTH(Result))) FROM #Export)>67108864
        THROW 50409,'Export limit exceeded.',1;
    IF NOT EXISTS(SELECT 1 FROM #Export) THROW 50404,'No released results.',1;
    IF @Kind<>'Pdf' AND (SELECT COUNT(*) FROM #Export)<>(
        SELECT COUNT(*) FROM pay.PayrollRun r JOIN pay.RunMember m ON m.PayrollRunId=r.PayrollRunId
        WHERE r.State='Locked' AND ((@Start IS NULL AND r.PayrollRunId=@Id)
            OR (r.PaymentDate>=@Start AND r.PaymentDate<@End)))
        THROW 50409,'Incomplete payroll export.',1;
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId)
    SELECT @ActorUserId,CONCAT('Export',@Kind),'pay.PayrollRunEmployee',ResultId FROM #Export;
    SELECT RunId,Month,PaymentDate,Revision,AdminCharge,EmployeeId,EmployeeCode,ResultId,Result,Net,Tds,Challan,Deposited FROM #Export ORDER BY EmployeeId,PaymentDate;
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_Report_Page
    @ActorUserId INT,@Kind VARCHAR(15),@FromDate DATE,@ToDate DATE,@PageNumber INT=1,@PageSize INT=20,
    @Search NVARCHAR(100)=NULL,@Export BIT=0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @Permission NVARCHAR(100)=CASE @Kind WHEN 'headcount' THEN 'Report.Workforce' WHEN 'attrition' THEN 'Report.Workforce'
        WHEN 'attendance' THEN 'Report.Time' WHEN 'payroll' THEN 'Report.Payroll' END;
    IF @Permission IS NULL OR @FromDate>@ToDate OR @FromDate IS NULL OR @ToDate IS NULL
        OR @PageNumber<1 OR @PageSize NOT BETWEEN 1 AND 100 OR DATEDIFF(DAY,@FromDate,@ToDate)>365
        THROW 50409,'Invalid report range.',1;
    EXEC auth.usp_Access_Require @ActorUserId,@Permission,@List=1;
    IF @Export=1 EXEC auth.usp_Access_Require @ActorUserId,'Report.Export';
    SELECT e.EmployeeId,e.EmployeeCode,e.DateOfJoining,e.DateOfExit INTO #People
    FROM hr.Employee e JOIN hr.ufn_EmployeeScope(@ActorUserId,@Permission) g ON e.EmployeeId=g.EmployeeId
    WHERE @Export=0 OR EXISTS(SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId,'Report.Export') x WHERE x.EmployeeId=e.EmployeeId);
    CREATE UNIQUE CLUSTERED INDEX IX_People ON #People(EmployeeId);
    IF @Export=1 AND @Kind='attendance' AND
        (SELECT COUNT_BIG(*) FROM #People)*(DATEDIFF(DAY,@FromDate,@ToDate)+1)>50000
        THROW 50409,'Export limit exceeded.',1;
    CREATE TABLE #Report(
        Label NVARCHAR(250) NOT NULL,Department NVARCHAR(150) NULL,AsOf DATE NOT NULL,
        Opening INT NULL,Joined INT NULL,Departed INT NULL,Closing INT NULL,Attrition DECIMAL(18,2) NULL,
        Status NVARCHAR(50) NULL,MinutesWorked INT NULL,LeaveDays DECIMAL(4,2) NULL,
        Gross DECIMAL(18,2) NULL,Tds DECIMAL(18,2) NULL,Net DECIMAL(18,2) NULL
    );
    IF @Kind IN ('headcount','attrition')
    BEGIN
        -- Opening is immediately before the period. Closing is after exits on its final date.
        INSERT #Report(Label,Department,AsOf,Opening,Joined,Departed,Closing,Attrition)
        SELECT l.Name,d.Name,@ToDate,SUM(a.Opening),SUM(a.Joined),SUM(a.Departed),SUM(a.Closing),
            CONVERT(DECIMAL(18,2),200.0*SUM(a.Departed)/NULLIF(SUM(a.Opening)+SUM(a.Closing),0))
        FROM #People p
        CROSS APPLY (VALUES
            (DATEADD(DAY,-1,@FromDate), IIF(p.DateOfJoining<@FromDate AND ISNULL(p.DateOfExit,'99991231')>=@FromDate,1,0),0,0,0),
            (p.DateOfJoining,0,IIF(p.DateOfJoining BETWEEN @FromDate AND @ToDate,1,0),0,0),
            (p.DateOfExit,0,0,IIF(p.DateOfExit BETWEEN @FromDate AND @ToDate,1,0),0),
            (@ToDate,0,0,0,IIF(p.DateOfJoining<=@ToDate AND ISNULL(p.DateOfExit,'99991231')>@ToDate,1,0))
        ) a(OnDate,Opening,Joined,Departed,Closing)
        CROSS APPLY (SELECT TOP(1) LocationId,DepartmentId FROM hr.EmploymentHistory
            WHERE EmployeeId=p.EmployeeId AND EffectiveFrom<=a.OnDate ORDER BY EffectiveFrom DESC,EmploymentHistoryId DESC) h
        JOIN org.Location l ON l.LocationId=h.LocationId JOIN org.Department d ON d.DepartmentId=h.DepartmentId
        WHERE a.Opening+a.Joined+a.Departed+a.Closing>0 AND (@Search IS NULL OR CHARINDEX(@Search,l.Name+' '+d.Name)>0)
        GROUP BY l.LocationId,d.DepartmentId,l.Name,d.Name;
    END
    ELSE IF @Kind='attendance'
    BEGIN
        INSERT #Report(Label,Department,AsOf,Status,MinutesWorked,LeaveDays)
        SELECT p.EmployeeCode,l.Name,a.WorkDate,a.Status,a.WorkedMinutes,a.LeaveDays
        FROM #People p JOIN att.AttendanceDay a ON p.EmployeeId=a.EmployeeId
        JOIN att.PeriodLock k ON a.PeriodLockId=k.PeriodLockId AND k.IsLocked=1
        JOIN org.Location l ON l.LocationId=a.LocationId
        WHERE a.WorkDate BETWEEN @FromDate AND @ToDate AND (@Search IS NULL OR CHARINDEX(@Search,p.EmployeeCode+' '+l.Name+' '+a.Status)>0)
        UNION ALL
        SELECT p.EmployeeCode,l.Name,d.WorkDate,a.Status,a.WorkedMinutes,a.LeaveDays
        FROM #People p CROSS JOIN att.ufn_Dates(@FromDate,@ToDate) d
        CROSS APPLY att.ufn_Day(p.EmployeeId,d.WorkDate) a LEFT JOIN org.Location l ON l.LocationId=a.LocationId
        WHERE NOT EXISTS(SELECT 1 FROM att.PeriodLock k WHERE k.IsLocked=1 AND d.WorkDate BETWEEN k.MonthStart AND EOMONTH(k.MonthStart))
        AND (@Search IS NULL OR CHARINDEX(@Search,CONCAT(p.EmployeeCode,' ',l.Name,' ',a.Status))>0);
    END
    ELSE
        INSERT #Report(Label,Department,AsOf,Gross,Tds,Net)
        SELECT JSON_VALUE(z.Inputs,'$.EmployeeCode'),CONCAT('Run #',r.PayrollRunId),r.PaymentDate,z.Gross,z.Tds,z.Net
        FROM #People p JOIN pay.PayrollRunEmployee z ON z.EmployeeId=p.EmployeeId
        JOIN pay.PayrollRun r ON z.PayrollRunId=r.PayrollRunId AND z.Revision=r.Revision
        WHERE r.State='Locked' AND r.PaymentDate BETWEEN @FromDate AND @ToDate
        AND (@Search IS NULL OR CHARINDEX(@Search,JSON_VALUE(z.Inputs,'$.EmployeeCode'))>0);
    IF @Export=1 AND (SELECT COUNT_BIG(*) FROM #Report)>50000 THROW 50409,'Export limit exceeded.',1;
    INSERT audit.AuditLog(UserId,Action,EntityName) VALUES(@ActorUserId,IIF(@Export=1,'Export','Read'),CONCAT('Report.',@Kind));
    SELECT COUNT(*) FROM #Report;
    SELECT Label,Department,AsOf,Opening,Joined,Departed,Closing,Attrition,Status,MinutesWorked,LeaveDays,Gross,Tds,Net
    FROM #Report ORDER BY AsOf DESC,Label,Department
    OFFSET (IIF(@Export=1,0,CONVERT(BIGINT,@PageNumber)-1)*@PageSize) ROWS
    FETCH NEXT (IIF(@Export=1,50000,@PageSize)) ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE audit.usp_Event_Page
    @ActorUserId INT,@PageNumber INT=1,@PageSize INT=20,@FromDate DATE=NULL,@ToDate DATE=NULL,
    @Search NVARCHAR(100)=NULL,@UserId INT=NULL,@Id BIGINT=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId,'Audit.Read';
    IF @PageNumber<1 OR @PageSize NOT BETWEEN 1 AND 100 OR @FromDate>@ToDate THROW 50409,'Invalid page.',1;
    SELECT AuditLogId AS Id,OccurredAtUtc,UserId,Action,EntityName,TRY_CONVERT(BIGINT,EntityId) EntityId
    INTO #Events FROM audit.AuditLog
    WHERE (@Id IS NULL OR AuditLogId=@Id) AND (@UserId IS NULL OR UserId=@UserId)
        AND (@FromDate IS NULL OR OccurredAtUtc>=DATEADD(MINUTE,-330,CONVERT(DATETIME2,@FromDate)))
        AND (@ToDate IS NULL OR OccurredAtUtc<DATEADD(MINUTE,1110,CONVERT(DATETIME2,@ToDate)))
        AND (@Search IS NULL OR CHARINDEX(@Search,CONCAT(Action,' ',EntityName,' ',TRY_CONVERT(BIGINT,EntityId)))>0) OPTION(RECOMPILE);
    SELECT COUNT(*) FROM #Events;
    SELECT Id,OccurredAtUtc,UserId,Action,EntityName,EntityId FROM #Events ORDER BY Id DESC
        OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
