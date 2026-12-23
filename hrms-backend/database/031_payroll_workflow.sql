SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
IF OBJECT_ID(N'pay.RunSnapshot', N'U') IS NULL
BEGIN
    CREATE TABLE pay.RunSnapshot (
        RunSnapshotId INT IDENTITY CONSTRAINT PK_RunSnapshot PRIMARY KEY,
        PayrollRunId INT NOT NULL REFERENCES pay.PayrollRun(PayrollRunId), Revision INT NOT NULL,
        Payload NVARCHAR(MAX) NOT NULL CHECK (ISJSON(Payload)=1), AdminCharge DECIMAL(18,2) NOT NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_RunSnapshot_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL
    );
    CREATE UNIQUE INDEX IX_RunSnapshot_1 ON pay.RunSnapshot (PayrollRunId,Revision);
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
        INSERT pay.PayrollRunEmployee(PayrollRunId,EmployeeId,Revision,Gross,Net,TaxablePay,Tds,Pt,Inputs,Result,CreatedBy)
        SELECT @Id,m.EmployeeId,@Revision,x.Gross,x.Net,x.TaxablePay,x.Tds,x.Pt,j.value,y.value,@ActorUserId
        FROM OPENJSON(@Results) y CROSS APPLY OPENJSON(y.value) WITH(EmployeeId INT,Gross DECIMAL(18,2),
            Net DECIMAL(18,2),TaxablePay DECIMAL(18,2),Tds DECIMAL(18,2),Pt DECIMAL(18,2)) x
        JOIN pay.RunMember m ON m.EmployeeId=x.EmployeeId AND m.PayrollRunId=@Id
        JOIN OPENJSON(@Inputs,'$.People') j ON CONVERT(INT,JSON_VALUE(j.value,'$.EmployeeId'))=m.EmployeeId;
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
CREATE OR ALTER PROCEDURE pay.usp_Run_Transition
    @ActorUserId INT, @Id INT,@RowVer BINARY(8),@Action VARCHAR(12),@Reason NVARCHAR(300)=NULL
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
CREATE OR ALTER TRIGGER pay.tr_PayrollRun_Immutable ON pay.PayrollRun
AFTER UPDATE,DELETE AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF EXISTS(SELECT 1 FROM deleted WHERE State='Locked') THROW 50409,'Immutable payroll record.',1;
END;
GO
CREATE OR ALTER TRIGGER pay.tr_PayrollRunEmployee_Immutable ON pay.PayrollRunEmployee
AFTER UPDATE,DELETE AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF EXISTS(SELECT 1 FROM deleted) THROW 50409,'Immutable payroll record.',1;
END;
GO
CREATE OR ALTER TRIGGER pay.tr_PayrollLine_Immutable ON pay.PayrollLine
AFTER UPDATE,DELETE AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF EXISTS(SELECT 1 FROM deleted) THROW 50409,'Immutable payroll record.',1;
END;
GO
CREATE OR ALTER TRIGGER pay.tr_RunSnapshot_Immutable ON pay.RunSnapshot
AFTER UPDATE,DELETE AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF EXISTS(SELECT 1 FROM deleted) THROW 50409,'Immutable payroll record.',1;
END;
GO
CREATE OR ALTER TRIGGER pay.tr_PayrollAdjustment_Immutable ON pay.PayrollAdjustment
AFTER UPDATE,DELETE AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF EXISTS(SELECT 1 FROM deleted) THROW 50409,'Immutable payroll record.',1;
END;
GO
CREATE OR ALTER TRIGGER pay.tr_Payslip_Immutable ON pay.Payslip
AFTER UPDATE,DELETE AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF EXISTS(SELECT 1 FROM deleted) THROW 50409,'Immutable payroll record.',1;
END;
GO
CREATE OR ALTER TRIGGER pay.tr_RunMaker_Immutable ON pay.RunMaker
AFTER UPDATE,DELETE AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF EXISTS(SELECT 1 FROM deleted) THROW 50409,'Immutable payroll record.',1;
END;
GO
