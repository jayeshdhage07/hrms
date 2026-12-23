SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
-- Only extend the development fixture. Verified policy versions are never overwritten.
UPDATE pay.PayrollPolicy SET Rules=JSON_MODIFY(Rules,'$.EsiPeriodStarts',JSON_QUERY('[4,10]')),
    ModifiedAtUtc=SYSUTCDATETIME(),ModifiedBy=0
WHERE EffectiveFrom='20260401' AND IsVerified=0 AND JSON_QUERY(Rules,'$.EsiPeriodStarts') IS NULL;
IF @@ROWCOUNT>0 INSERT audit.AuditLog(UserId,Action,EntityName,EntityId)
    SELECT 0,'Configure','pay.PayrollPolicy',PayrollPolicyId FROM pay.PayrollPolicy WHERE EffectiveFrom='20260401';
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
            JSON_QUERY(ISNULL((SELECT r.MonthStart AS Month FROM pay.PayrollRunEmployee z
                JOIN pay.PayrollRun r ON r.PayrollRunId=z.PayrollRunId AND r.Revision=z.Revision
                WHERE z.EmployeeId=e.EmployeeId AND r.MonthStart<@Month AND r.MonthStart>=DATEFROMPARTS(@Yr,4,1)
                AND r.State='Locked' AND JSON_VALUE(z.Result,'$.Postings[0].Current.Covered')='true'
                ORDER BY r.MonthStart FOR JSON PATH),N'[]')) AS CoverageHistory,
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
             FROM pay.PayrollRunEmployee h JOIN pay.PayrollRun r ON r.PayrollRunId=h.PayrollRunId AND r.Revision=h.Revision
             WHERE h.EmployeeId=e.EmployeeId AND r.State='Locked' AND r.PaymentDate>=DATEFROMPARTS(@Yr,4,1) AND r.PaymentDate<=@Paid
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
CREATE OR ALTER PROCEDURE pay.usp_Run_Transition
    @ActorUserId INT, @Id INT,@RowVer BINARY(8),@Action VARCHAR(12),@Reason NVARCHAR(300)=NULL,@AllowProvisional BIT=0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC pay.usp_WriteGuard;
        DECLARE @State VARCHAR(12),@Revision INT,@Payload NVARCHAR(MAX),@Permission NVARCHAR(100);
        SET @Permission=IIF(@Action='Publish','Payslip.Publish','Payroll.Approve');
        EXEC auth.usp_Access_Require @ActorUserId,@Permission;
        SELECT @State=State,@Revision=Revision FROM pay.PayrollRun WITH(UPDLOCK,HOLDLOCK)
        WHERE PayrollRunId=@Id AND RowVer=@RowVer;
        IF @State IS NULL THROW 50409,'Payroll state changed.',1;
        IF @Action IN ('Approve','Lock','Publish') AND ISNULL(@AllowProvisional,0)=0 AND NOT EXISTS(
            SELECT 1 FROM pay.RunSnapshot WHERE PayrollRunId=@Id AND Revision=@Revision AND JSON_VALUE(Payload,'$.IsVerified')='true')
            THROW 50409,'Unverified payroll policy.',1;
        IF @Action='Publish'
        BEGIN
            IF @State<>'Locked' THROW 50409,'Lock required before release.',1;
            INSERT pay.Payslip(PayrollRunEmployeeId,CreatedBy)
            SELECT PayrollRunEmployeeId,@ActorUserId FROM pay.PayrollRunEmployee WHERE PayrollRunId=@Id AND Revision=@Revision;
            INSERT audit.AuditLog(UserId,Action,EntityName,EntityId)
            SELECT @ActorUserId,'Publish','pay.Payslip',p.PayslipId FROM pay.Payslip p JOIN pay.PayrollRunEmployee z
            ON z.PayrollRunEmployeeId=p.PayrollRunEmployeeId WHERE z.PayrollRunId=@Id;
        END
        ELSE
        BEGIN
            IF EXISTS(SELECT 1 FROM pay.RunMaker WHERE PayrollRunId=@Id AND UserId=@ActorUserId)
                THROW 50403,'An independent checker is required.',1;
            IF @Action='Withdraw'
            BEGIN
                IF @State NOT IN ('Calculated','Approved') OR NULLIF(TRIM(@Reason),'') IS NULL
                    THROW 50409,'Withdrawal requires a reason.',1;
                UPDATE pay.PayrollRun SET State='Draft',ApprovedBy=NULL,ApprovedAtUtc=NULL,WithdrawalReason=@Reason,
                    ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME() WHERE PayrollRunId=@Id;
            END
            ELSE
            BEGIN
                IF @Action NOT IN ('Approve','Lock') THROW 50409,'Invalid action.',1;
                EXEC pay.usp_Run_Source @ActorUserId,@Id,@RowVer,@Action,@Payload OUTPUT;
                IF NOT EXISTS(SELECT 1 FROM pay.RunSnapshot WHERE PayrollRunId=@Id AND Revision=@Revision
                    AND Payload COLLATE Latin1_General_100_BIN2=@Payload)
                    THROW 50409,'Payroll input changed.',1;
                IF @Action='Approve'
                    UPDATE pay.PayrollRun SET State='Approved',ApprovedBy=@ActorUserId,ApprovedAtUtc=SYSUTCDATETIME(),
                        ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME() WHERE PayrollRunId=@Id;
                ELSE
                    UPDATE pay.PayrollRun SET State='Locked',LockedAtUtc=SYSUTCDATETIME(),
                        ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME() WHERE PayrollRunId=@Id;
            END;
        END;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId,Details)
        VALUES(@ActorUserId,@Action,'pay.PayrollRun',@Id,(SELECT @Revision AS Revision,@Reason AS Reason FOR JSON PATH,WITHOUT_ARRAY_WRAPPER));
        SELECT PayrollRunId,RowVer FROM pay.PayrollRun WHERE PayrollRunId=@Id;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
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
    SELECT r.PayrollRunId AS RunId,r.MonthStart AS Month,r.PaymentDate,r.Revision,r.AdminCharge,z.EmployeeId,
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
