SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE pay.usp_Final_Source
    @ActorUserId INT,@Id INT,@RowVer BINARY(8),@Purpose VARCHAR(10),@Payload NVARCHAR(MAX) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC pay.usp_WriteGuard;
    EXEC att.usp_Period_Guard;
    DECLARE @Employee INT,@Last DATE,@Permission NVARCHAR(100)=IIF(@Purpose='Approve','Payroll.Approve','Payroll.Prepare');
    SELECT @Employee=EmployeeId,@Last=LastWorkingDate FROM hr.ExitRequest WITH(UPDLOCK,HOLDLOCK)
        WHERE ExitRequestId=@Id AND Stage='Notice' AND RowVer=@RowVer;
    IF @Employee IS NULL THROW 50409,'Exit changed.',1;
    EXEC auth.usp_Access_Require @ActorUserId,@Permission,@Employee;
    IF EXISTS(SELECT 1 FROM auth.AppUser WHERE EmployeeId=@Employee AND UserId=@ActorUserId)
        THROW 50403,'Independent settlement required.',1;
    IF @Last>=CONVERT(DATE,DATEADD(MINUTE,330,SYSUTCDATETIME())) OR
        EXISTS(SELECT 1 FROM hr.ClearanceItem WHERE ExitRequestId=@Id AND CompletedAtUtc IS NULL)
        OR NOT EXISTS(SELECT 1 FROM hr.ClearanceItem WHERE ExitRequestId=@Id)
        THROW 50409,'Wait for exit and complete clearance.',1;
    IF (SELECT COUNT(*) FROM pay.GratuityRule WITH(HOLDLOCK) WHERE @Last BETWEEN EffectiveFrom AND EffectiveTo)<>1
        THROW 50409,'Check gratuity rule.',1;
    IF EXISTS(SELECT 1 FROM pay.RunMember m JOIN pay.PayrollRun r ON m.PayrollRunId=r.PayrollRunId
        WHERE m.EmployeeId=@Employee AND r.State<>'Locked') THROW 50409,'Finalize regular payroll first.',1;
    IF EXISTS(SELECT 1 FROM lv.LeaveRequest WHERE EmployeeId=@Employee AND Status='Pending')
        THROW 50409,'Resolve pending approvals first.',1;
    SELECT @Payload=(SELECT x.ExitRequestId AS ExitId,x.EmployeeId,e.EmployeeCode,e.DateOfJoining AS Joined,e.EmploymentType,
        x.LastWorkingDate AS LastDay,x.NoticeRecovery,x.RowVer,p.ExitPolicyId,p.EarnedLeaveId,p.Divisor AS LeaveDivisor,
        (SELECT ISNULL(SUM(l.Amount),0) FROM lv.LeaveLedger l WITH(HOLDLOCK)
            WHERE l.EmployeeId=x.EmployeeId AND l.LeaveTypeId=p.EarnedLeaveId AND l.EntryDate<=@Last) AS Balance,
        g.GratuityRuleId,g.Verified,g.MinimumYears,g.FixedYears,g.ExtraMonths,g.DaysEarned,g.Divisor,g.Ceiling,
        z.PayrollRunEmployeeId AS ResultId,z.Net AS SalaryNet,z.PayrollRunId
        FROM hr.ExitRequest x JOIN hr.Employee e WITH(HOLDLOCK) ON x.EmployeeId=e.EmployeeId
        JOIN pay.GratuityRule g ON @Last BETWEEN g.EffectiveFrom AND g.EffectiveTo
        JOIN pay.PayrollRunEmployee z ON z.EmployeeId=x.EmployeeId
        JOIN pay.PayrollRun r ON r.PayrollRunId=z.PayrollRunId AND r.Revision=z.Revision
        CROSS APPLY (SELECT TOP(1) ExitPolicyId,EarnedLeaveId,Divisor FROM hr.ExitPolicy
            WHERE EmploymentType=e.EmploymentType AND EffectiveFrom<=@Last ORDER BY EffectiveFrom DESC) p
        WHERE x.ExitRequestId=@Id AND e.DateOfExit=@Last AND r.State='Locked' AND EOMONTH(r.MonthStart)=EOMONTH(@Last)
        AND p.EarnedLeaveId IS NOT NULL AND p.Divisor IS NOT NULL FOR JSON PATH,WITHOUT_ARRAY_WRAPPER);
    IF @Payload IS NULL THROW 50409,'Check settlement inputs.',1;
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'SettlementRead','pay.PayrollRunEmployee',JSON_VALUE(@Payload,'$.ResultId'));
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Final_Save
    @ActorUserId INT,@Id INT,@RowVer BINARY(8),@Inputs NVARCHAR(MAX),@Result NVARCHAR(MAX),@AllowProvisional BIT=0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Current NVARCHAR(MAX);
        EXEC pay.usp_Final_Source @ActorUserId,@Id,@RowVer,'Calculate',@Current OUTPUT;
        IF @Current COLLATE Latin1_General_100_BIN2<>@Inputs OR @Inputs IS NULL
            OR (@AllowProvisional=0 AND JSON_VALUE(@Current,'$.Verified')<>'true')
            THROW 50409,'Settlement inputs changed.',1;
        INSERT pay.FinalSettlement(ExitRequestId,PayrollRunEmployeeId,Stage,Inputs,Result,Net,CreatedBy)
            VALUES(@Id,JSON_VALUE(@Current,'$.ResultId'),'Calculated',@Current,@Result,JSON_VALUE(@Result,'$.Net'),@ActorUserId);
        DECLARE @New INT=SCOPE_IDENTITY();
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Calculate','pay.FinalSettlement',@New);
        SELECT FinalSettlementId,RowVer FROM pay.FinalSettlement WHERE FinalSettlementId=@New;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Final_Decide
    @ActorUserId INT,@Id INT,@RowVer BINARY(8),@Action VARCHAR(10),@AllowProvisional BIT=0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC pay.usp_WriteGuard;
        DECLARE @Exit INT,@Employee INT,@Version BINARY(8),@Stage VARCHAR(12),@Inputs NVARCHAR(MAX),@Current NVARCHAR(MAX),@Net DECIMAL(18,2);
        DECLARE @Permission NVARCHAR(100)=IIF(@Action='Publish','Settlement.Publish','Payroll.Approve');
        SELECT @Exit=s.ExitRequestId,@Employee=x.EmployeeId,@Version=x.RowVer,@Stage=s.Stage,@Inputs=s.Inputs,@Net=s.Net
            FROM pay.FinalSettlement s WITH(UPDLOCK,HOLDLOCK) JOIN hr.ExitRequest x ON s.ExitRequestId=x.ExitRequestId
            WHERE s.FinalSettlementId=@Id AND s.RowVer=@RowVer;
        IF @Exit IS NULL THROW 50409,'Settlement inputs changed.',1;
        EXEC auth.usp_Access_Require @ActorUserId,@Permission,@Employee;
        IF EXISTS(SELECT 1 FROM auth.AppUser WHERE UserId=@ActorUserId AND EmployeeId=@Employee)
            THROW 50403,'Independent settlement required.',1;
        IF @Action<>'Withdraw' AND @AllowProvisional=0 AND JSON_VALUE(@Inputs,'$.Verified')<>'true'
            THROW 50409,'Check gratuity rule.',1;
        IF @Action='Publish' AND @Stage='Locked'
            UPDATE pay.FinalSettlement SET Stage='Published',ModifiedAtUtc=SYSUTCDATETIME(),ModifiedBy=@ActorUserId
                WHERE FinalSettlementId=@Id;
        ELSE IF @Action IN ('Approve','Withdraw') AND @Stage='Calculated'
        BEGIN
            IF EXISTS(SELECT 1 FROM pay.FinalSettlement WHERE ExitRequestId=@Exit AND CreatedBy=@ActorUserId)
                THROW 50403,'Independent settlement required.',1;
            IF @Action='Approve'
            BEGIN
                EXEC pay.usp_Final_Source @ActorUserId,@Exit,@Version,'Approve',@Current OUTPUT;
                IF @Current COLLATE Latin1_General_100_BIN2<>@Inputs THROW 50409,'Settlement inputs changed.',1;
                DECLARE @Balance DECIMAL(9,2)=JSON_VALUE(@Current,'$.Balance');
                IF @Balance>0
                BEGIN
                    INSERT lv.LeaveLedger(EmployeeId,LeaveTypeId,EntryDate,Kind,Amount,Reason,CreatedBy)
                    VALUES(@Employee,JSON_VALUE(@Current,'$.EarnedLeaveId'),JSON_VALUE(@Current,'$.LastDay'),'Encashment',-@Balance,'Final settlement',@ActorUserId);
                    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Encash','lv.LeaveLedger',SCOPE_IDENTITY());
                END;
                UPDATE pay.FinalSettlement SET Stage='Locked',ApprovedBy=@ActorUserId,ApprovedAtUtc=SYSUTCDATETIME(),
                    ModifiedAtUtc=SYSUTCDATETIME(),ModifiedBy=@ActorUserId WHERE FinalSettlementId=@Id;
            END
            ELSE UPDATE pay.FinalSettlement SET Stage='Withdrawn',ModifiedAtUtc=SYSUTCDATETIME(),ModifiedBy=@ActorUserId
                WHERE FinalSettlementId=@Id;
        END
        ELSE THROW 50409,'Invalid settlement transition.',1;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,@Action,'pay.FinalSettlement',@Id);
        SELECT FinalSettlementId,RowVer FROM pay.FinalSettlement WHERE FinalSettlementId=@Id;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
