SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
IF COL_LENGTH('hr.ExitRequest','Stage') IS NULL
BEGIN
    ALTER TABLE hr.ExitRequest ADD Stage VARCHAR(12) NOT NULL DEFAULT 'Submitted',NoticeDays INT NULL,
        NoticeRecovery DECIMAL(18,2) NOT NULL DEFAULT 0,DecisionNote NVARCHAR(300) NULL,ClosingReference NVARCHAR(300) NULL;
    ALTER TABLE hr.ClearanceItem ADD Remarks NVARCHAR(300) NULL;
    ALTER TABLE hr.EmploymentHistory ADD EndedOn DATE NULL;
END;
GO
IF OBJECT_ID('hr.ExitPolicy','U') IS NULL
BEGIN
    CREATE TABLE hr.ExitPolicy(
        ExitPolicyId INT IDENTITY CONSTRAINT PK_ExitPolicy PRIMARY KEY,
        EmploymentType VARCHAR(20) NOT NULL, EffectiveFrom DATE NOT NULL,
        NoticeDays INT NOT NULL CHECK(NoticeDays BETWEEN 0 AND 3650),
        EarnedLeaveId INT NULL REFERENCES lv.LeaveType(LeaveTypeId),
        Divisor DECIMAL(6,2) NULL CHECK(Divisor>0),
        CreatedBy INT NOT NULL,CreatedAtUtc DATETIME2(3) NOT NULL DEFAULT SYSUTCDATETIME(),
        ModifiedBy INT NULL,ModifiedAtUtc DATETIME2(3) NULL,RowVer ROWVERSION NOT NULL,
        CONSTRAINT UQ_ExitPolicy UNIQUE(EmploymentType,EffectiveFrom)
    );
    CREATE INDEX IX_ExitPolicy_Leave ON hr.ExitPolicy(EarnedLeaveId);
    INSERT hr.ExitPolicy(EmploymentType,EffectiveFrom,NoticeDays,CreatedBy)
    SELECT v.Category,'19000101',30,0 FROM (VALUES('Permanent'),('FixedTerm'),('Intern'),('Contract'))v(Category);
END;
GO
IF OBJECT_ID('pay.GratuityRule','U') IS NULL
BEGIN
    CREATE TABLE pay.GratuityRule(
        GratuityRuleId INT IDENTITY CONSTRAINT PK_GratuityRule PRIMARY KEY,
        EffectiveFrom DATE NOT NULL UNIQUE,EffectiveTo DATE NOT NULL,Verified BIT NOT NULL,
        MinimumYears INT NOT NULL,FixedYears INT NOT NULL,ExtraMonths INT NOT NULL,
        DaysEarned INT NOT NULL,Divisor INT NOT NULL,Ceiling DECIMAL(18,2) NOT NULL,
        CreatedBy INT NOT NULL,CreatedAtUtc DATETIME2(3) NOT NULL DEFAULT SYSUTCDATETIME(),
        ModifiedBy INT NULL,ModifiedAtUtc DATETIME2(3) NULL,RowVer ROWVERSION NOT NULL
    );
    -- Provisional example only. The production gate is independent of payroll verification.
    INSERT pay.GratuityRule(EffectiveFrom,EffectiveTo,Verified,MinimumYears,FixedYears,ExtraMonths,DaysEarned,Divisor,Ceiling,CreatedBy)
    VALUES('20260401','20270331',0,5,1,6,15,26,2000000,0);
END;
GO
IF OBJECT_ID('pay.FinalSettlement','U') IS NULL
BEGIN
    CREATE TABLE pay.FinalSettlement(
        FinalSettlementId INT IDENTITY CONSTRAINT PK_FinalSettlement PRIMARY KEY,
        ExitRequestId INT NOT NULL REFERENCES hr.ExitRequest(ExitRequestId),
        PayrollRunEmployeeId INT NOT NULL REFERENCES pay.PayrollRunEmployee(PayrollRunEmployeeId),
        Stage VARCHAR(12) NOT NULL CHECK(Stage IN ('Calculated','Withdrawn','Locked','Published')),
        Inputs NVARCHAR(MAX) NOT NULL CHECK(ISJSON(Inputs)=1),
        Result NVARCHAR(MAX) NOT NULL CHECK(ISJSON(Result)=1),Net DECIMAL(18,2) NOT NULL CHECK(Net>=0),
        ApprovedBy INT NULL,ApprovedAtUtc DATETIME2(3) NULL,
        CreatedBy INT NOT NULL,CreatedAtUtc DATETIME2(3) NOT NULL DEFAULT SYSUTCDATETIME(),
        ModifiedBy INT NULL,ModifiedAtUtc DATETIME2(3) NULL,RowVer ROWVERSION NOT NULL,
        CONSTRAINT CK_Settlement_Checker CHECK (CreatedBy<>ApprovedBy)
    );
    CREATE UNIQUE INDEX IX_FinalSettlement_Exit ON pay.FinalSettlement(ExitRequestId) WHERE Stage<>'Withdrawn';
    CREATE UNIQUE INDEX IX_FinalSettlement_Result ON pay.FinalSettlement(PayrollRunEmployeeId) WHERE Stage<>'Withdrawn';
END;
GO
CREATE OR ALTER TRIGGER pay.tr_Settlement_Protect ON pay.FinalSettlement AFTER UPDATE,DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS(SELECT 1 FROM deleted d LEFT JOIN inserted i ON d.FinalSettlementId=i.FinalSettlementId
        WHERE i.FinalSettlementId IS NULL OR d.Stage IN ('Published','Withdrawn')
        OR (d.Stage='Calculated' AND i.Stage NOT IN ('Withdrawn','Locked'))
        OR (d.Stage='Locked' AND (i.Stage<>'Published' OR ISNULL(i.ApprovedBy,0)<>d.ApprovedBy))
        OR i.Net<>d.Net OR i.Result COLLATE Latin1_General_100_BIN2<>d.Result OR i.Inputs COLLATE Latin1_General_100_BIN2<>d.Inputs
        OR i.PayrollRunEmployeeId<>d.PayrollRunEmployeeId OR i.ExitRequestId<>d.ExitRequestId OR i.CreatedBy<>d.CreatedBy)
        THROW 50409,'Immutable settlement.',1;
END;
GO
DECLARE @Grants TABLE(RoleName NVARCHAR(50),Code NVARCHAR(100),DataScope VARCHAR(4));
INSERT @Grants VALUES ('HRAdmin','Report.Workforce','All'),('HRAdmin','Report.Time','All'),('HRAdmin','Report.Export','All'),
    ('Manager','Report.Time','Team'),('Manager','Report.Workforce','Team'),('PayrollAdmin','Report.Export','All'),
    ('PayrollAdmin','Settlement.Read','All'),('PayrollAdmin','Settlement.Publish','All'),
    ('Employee','Settlement.Read','Own'),('Manager','Settlement.Read','Own');
INSERT INTO auth.Permission (Code)
SELECT DISTINCT g.Code FROM @Grants AS g
WHERE NOT EXISTS (SELECT 1 FROM auth.Permission AS p WHERE p.Code = g.Code);

INSERT INTO auth.RolePermission (RoleId, PermissionId)
SELECT DISTINCT r.RoleId, p.PermissionId
FROM @Grants AS g
JOIN auth.Role AS r ON r.Name = g.RoleName
JOIN auth.Permission AS p ON p.Code = g.Code
WHERE NOT EXISTS (SELECT 1 FROM auth.RolePermission AS rp
    WHERE rp.RoleId = r.RoleId AND rp.PermissionId = p.PermissionId);

INSERT INTO auth.RolePermissionScope (RoleId, PermissionId, DataScope)
SELECT r.RoleId, p.PermissionId, g.DataScope
FROM @Grants AS g
JOIN auth.Role AS r ON r.Name = g.RoleName
JOIN auth.Permission AS p ON p.Code = g.Code
WHERE NOT EXISTS (SELECT 1 FROM auth.RolePermissionScope AS s
    WHERE s.RoleId = r.RoleId AND s.PermissionId = p.PermissionId AND s.DataScope = g.DataScope);

GO
GRANT EXECUTE ON SCHEMA::audit TO app_executor;
GO
CREATE OR ALTER PROCEDURE hr.usp_ExitPolicy_Create
    @ActorUserId INT,@EmploymentType VARCHAR(20),@EffectiveFrom DATE,@NoticeDays INT,@EarnedLeaveId INT,@Divisor DECIMAL(6,2)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId,'Exit.Manage';
        EXEC pay.usp_WriteGuard;
        IF NOT EXISTS(SELECT 1 FROM lv.LeaveType WHERE LeaveTypeId=@EarnedLeaveId AND IsPaid=1 AND IsActive=1)
            THROW 50409,'Choose a paid earned leave type.',1;
        INSERT hr.ExitPolicy(EmploymentType,EffectiveFrom,NoticeDays,EarnedLeaveId,Divisor,CreatedBy)
        VALUES(@EmploymentType,@EffectiveFrom,@NoticeDays,@EarnedLeaveId,@Divisor,@ActorUserId);
        DECLARE @Id INT=SCOPE_IDENTITY();
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Create','hr.ExitPolicy',@Id);
        SELECT ExitPolicyId,RowVer FROM hr.ExitPolicy WHERE ExitPolicyId=@Id;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
