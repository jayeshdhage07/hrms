SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
IF OBJECT_ID(N'pay.PayrollPolicy', N'U') IS NULL
BEGIN
    CREATE TABLE pay.PayrollPolicy (
        PayrollPolicyId INT IDENTITY CONSTRAINT PK_PayrollPolicy PRIMARY KEY,
        EffectiveFrom DATE NOT NULL, EffectiveTo DATE NOT NULL, IsVerified BIT NOT NULL,
        Rules NVARCHAR(MAX) NOT NULL CHECK (ISJSON(Rules)=1),
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_PayrollPolicy_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL
    );
    CREATE UNIQUE INDEX IX_PayrollPolicy_1 ON pay.PayrollPolicy (EffectiveFrom);
END;
GO

IF OBJECT_ID(N'pay.SalaryComponent', N'U') IS NULL
BEGIN
    CREATE TABLE pay.SalaryComponent (
        SalaryComponentId INT IDENTITY CONSTRAINT PK_SalaryComponent PRIMARY KEY,
        Code VARCHAR(20) NOT NULL, Name NVARCHAR(100) NOT NULL, Kind VARCHAR(16) NOT NULL,
        Taxable BIT NOT NULL, PtIncluded BIT NOT NULL, Prorate BIT NOT NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_SalaryComponent_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL,
        CONSTRAINT CK_Component_Kind CHECK(Kind IN ('Wage','Excluded','Other','Reimbursement','Deduction'))
    );
    CREATE UNIQUE INDEX IX_SalaryComponent_1 ON pay.SalaryComponent (Code);
END;
GO

IF OBJECT_ID(N'pay.SalaryStructure', N'U') IS NULL
BEGIN
    CREATE TABLE pay.SalaryStructure (
        SalaryStructureId INT IDENTITY CONSTRAINT PK_SalaryStructure PRIMARY KEY,
        Name NVARCHAR(100) NOT NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_SalaryStructure_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL
    );
    CREATE UNIQUE INDEX IX_SalaryStructure_1 ON pay.SalaryStructure (Name);
END;
GO

IF OBJECT_ID(N'pay.StructureComponent', N'U') IS NULL
BEGIN
    CREATE TABLE pay.StructureComponent (
        StructureComponentId INT IDENTITY CONSTRAINT PK_StructureComponent PRIMARY KEY,
        SalaryStructureId INT NOT NULL REFERENCES pay.SalaryStructure(SalaryStructureId),
        SalaryComponentId INT NOT NULL REFERENCES pay.SalaryComponent(SalaryComponentId),
        BaseId INT NULL REFERENCES pay.SalaryComponent(SalaryComponentId), Amount DECIMAL(18,2) NOT NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_StructureComponent_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL,
        CONSTRAINT CK_Structure_Amount CHECK(Amount>0 AND (BaseId IS NULL OR BaseId<>SalaryComponentId))
    );
    CREATE UNIQUE INDEX IX_StructureComponent_1 ON pay.StructureComponent (SalaryStructureId,SalaryComponentId);
    CREATE INDEX IX_StructureComponent_2 ON pay.StructureComponent (SalaryComponentId);
    CREATE INDEX IX_StructureComponent_3 ON pay.StructureComponent (BaseId);
END;
GO

IF OBJECT_ID(N'pay.EmployeeSalary', N'U') IS NULL
BEGIN
    CREATE TABLE pay.EmployeeSalary (
        EmployeeSalaryId INT IDENTITY CONSTRAINT PK_EmployeeSalary PRIMARY KEY,
        EmployeeId INT NOT NULL REFERENCES hr.Employee(EmployeeId), SalaryStructureId INT NOT NULL REFERENCES pay.SalaryStructure(SalaryStructureId),
        EffectiveFrom DATE NOT NULL, EffectiveTo DATE NULL,
        PfMode VARCHAR(10) NOT NULL, Pension BIT NOT NULL, Vpf DECIMAL(18,2) NOT NULL,
        EsiMode VARCHAR(12) NOT NULL, Disability BIT NOT NULL, ExemptEmployee BIT NOT NULL, ExemptEmployer BIT NOT NULL,
        Lwf BIT NOT NULL, PtExempt BIT NOT NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_EmployeeSalary_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL,
        CONSTRAINT CK_Salary_Eligibility CHECK(EffectiveTo>=EffectiveFrom AND Vpf>=0 AND PfMode IN ('Capped','Actual','Excluded')
        AND EsiMode IN ('Assess','Continue','Excluded') AND (PfMode<>'Excluded' OR (Pension=0 AND Vpf=0)))
    );
    CREATE UNIQUE INDEX IX_EmployeeSalary_1 ON pay.EmployeeSalary (EmployeeId,EffectiveFrom);
    CREATE INDEX IX_EmployeeSalary_2 ON pay.EmployeeSalary (SalaryStructureId);
END;
GO

IF OBJECT_ID(N'pay.TaxDeclaration', N'U') IS NULL
BEGIN
    CREATE TABLE pay.TaxDeclaration (
        TaxDeclarationId INT IDENTITY CONSTRAINT PK_TaxDeclaration PRIMARY KEY,
        EmployeeId INT NOT NULL REFERENCES hr.Employee(EmployeeId), TaxYear INT NOT NULL, Regime VARCHAR(4) NOT NULL,
        Savings DECIMAL(18,2) NOT NULL, OtherDeductions DECIMAL(18,2) NOT NULL, Exemptions DECIMAL(18,2) NOT NULL,
        PreviousIncome DECIMAL(18,2) NOT NULL, PreviousTds DECIMAL(18,2) NOT NULL, OtherIncome DECIMAL(18,2) NOT NULL,
        Relief DECIMAL(18,2) NOT NULL, AnnualPt DECIMAL(18,2) NOT NULL, FutureSalary DECIMAL(18,2) NULL,
        Status VARCHAR(12) NOT NULL, ReviewedBy INT NULL, ReviewNote NVARCHAR(300) NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_TaxDeclaration_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL,
        CONSTRAINT CK_Tax_Values CHECK(Regime IN ('New','Old') AND Status IN ('Submitted','Verified','Rejected','Superseded')
        AND Savings>=0 AND OtherDeductions>=0 AND Exemptions>=0 AND PreviousIncome>=0 AND PreviousTds>=0
        AND OtherIncome>=0 AND Relief>=0 AND AnnualPt>=0 AND FutureSalary>=0)
    );
    CREATE INDEX IX_TaxDeclaration_1 ON pay.TaxDeclaration (EmployeeId,TaxYear,Status);
END;
GO

IF OBJECT_ID(N'pay.PayrollRun', N'U') IS NULL
BEGIN
    CREATE TABLE pay.PayrollRun (
        PayrollRunId INT IDENTITY CONSTRAINT PK_PayrollRun PRIMARY KEY,
        MonthStart DATE NOT NULL, PaymentDate DATE NOT NULL, State VARCHAR(12) NOT NULL,
        Revision INT NOT NULL CONSTRAINT DF_PayRun_Revision DEFAULT 0, PeriodLockId INT NULL REFERENCES att.PeriodLock(PeriodLockId),
        ApprovedBy INT NULL, ApprovedAtUtc DATETIME2(3) NULL, LockedAtUtc DATETIME2(3) NULL, WithdrawalReason NVARCHAR(300) NULL,
        AdminCharge DECIMAL(18,2) NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_PayrollRun_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL,
        CONSTRAINT CK_PayRun_State CHECK (State IN ('Draft','Calculated','Approved','Locked') AND DAY(MonthStart)=1)
    );
    CREATE INDEX IX_PayrollRun_1 ON pay.PayrollRun (MonthStart);
    CREATE INDEX IX_PayrollRun_2 ON pay.PayrollRun (PeriodLockId);
END;
GO

IF OBJECT_ID(N'pay.RunMember', N'U') IS NULL
BEGIN
    CREATE TABLE pay.RunMember (
        RunMemberId INT IDENTITY CONSTRAINT PK_RunMember PRIMARY KEY,
        PayrollRunId INT NOT NULL REFERENCES pay.PayrollRun(PayrollRunId), EmployeeId INT NOT NULL REFERENCES hr.Employee(EmployeeId), MonthStart DATE NOT NULL, ConfirmedUnpaid DECIMAL(5,2) NULL,
        Resolution NVARCHAR(300) NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_RunMember_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL,
        CONSTRAINT CK_RunMember_Lop CHECK(ConfirmedUnpaid BETWEEN 0 AND 31 AND ConfirmedUnpaid*2=FLOOR(ConfirmedUnpaid*2))
    );
    CREATE UNIQUE INDEX IX_RunMember_1 ON pay.RunMember (EmployeeId,MonthStart);
    CREATE UNIQUE INDEX IX_RunMember_2 ON pay.RunMember (PayrollRunId,EmployeeId);
END;
GO

IF OBJECT_ID(N'pay.RunMaker', N'U') IS NULL
BEGIN
    CREATE TABLE pay.RunMaker (
        RunMakerId INT IDENTITY CONSTRAINT PK_RunMaker PRIMARY KEY,
        PayrollRunId INT NOT NULL REFERENCES pay.PayrollRun(PayrollRunId), UserId INT NOT NULL REFERENCES auth.AppUser(UserId),
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_RunMaker_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL
    );
    CREATE UNIQUE INDEX IX_RunMaker_1 ON pay.RunMaker (PayrollRunId,UserId);
    CREATE INDEX IX_RunMaker_2 ON pay.RunMaker (UserId);
END;
GO

IF OBJECT_ID(N'pay.PayrollRunEmployee', N'U') IS NULL
BEGIN
    CREATE TABLE pay.PayrollRunEmployee (
        PayrollRunEmployeeId INT IDENTITY CONSTRAINT PK_PayrollRunEmployee PRIMARY KEY,
        PayrollRunId INT NOT NULL REFERENCES pay.PayrollRun(PayrollRunId), EmployeeId INT NOT NULL REFERENCES hr.Employee(EmployeeId), Revision INT NOT NULL, Gross DECIMAL(18,2) NOT NULL, Net DECIMAL(18,2) NOT NULL,
        TaxablePay DECIMAL(18,2) NOT NULL, Tds DECIMAL(18,2) NOT NULL, Pt DECIMAL(18,2) NOT NULL,
        Inputs NVARCHAR(MAX) NOT NULL, Result NVARCHAR(MAX) NOT NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_PayrollRunEmployee_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL,
        CONSTRAINT CK_PayResult CHECK(ISJSON(Inputs)=1 AND ISJSON(Result)=1 AND Net>=0)
    );
    CREATE UNIQUE INDEX IX_PayrollRunEmployee_1 ON pay.PayrollRunEmployee (PayrollRunId,Revision,EmployeeId);
    CREATE INDEX IX_PayrollRunEmployee_2 ON pay.PayrollRunEmployee (EmployeeId,PayrollRunId);
END;
GO

IF OBJECT_ID(N'pay.PayrollAdjustment', N'U') IS NULL
BEGIN
    CREATE TABLE pay.PayrollAdjustment (
        PayrollAdjustmentId INT IDENTITY CONSTRAINT PK_PayrollAdjustment PRIMARY KEY,
        PayrollRunId INT NOT NULL REFERENCES pay.PayrollRun(PayrollRunId), EmployeeId INT NOT NULL REFERENCES hr.Employee(EmployeeId), SourceResultId INT NOT NULL REFERENCES pay.PayrollRunEmployee(PayrollRunEmployeeId),
        Amount DECIMAL(18,2) NOT NULL, Reference VARCHAR(50) NOT NULL, RecoveryApproved BIT NOT NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_PayrollAdjustment_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL,
        CONSTRAINT CK_PayAdjustment CHECK(Amount>0)
    );
    CREATE UNIQUE INDEX IX_PayrollAdjustment_1 ON pay.PayrollAdjustment (SourceResultId);
    CREATE UNIQUE INDEX IX_PayrollAdjustment_2 ON pay.PayrollAdjustment (Reference);
    CREATE UNIQUE INDEX IX_PayrollAdjustment_3 ON pay.PayrollAdjustment (PayrollRunId,EmployeeId);
    CREATE INDEX IX_PayrollAdjustment_4 ON pay.PayrollAdjustment (EmployeeId);
END;
GO

IF OBJECT_ID(N'pay.PayrollLine', N'U') IS NULL
BEGIN
    CREATE TABLE pay.PayrollLine (
        PayrollLineId INT IDENTITY CONSTRAINT PK_PayrollLine PRIMARY KEY,
        PayrollRunEmployeeId INT NOT NULL REFERENCES pay.PayrollRunEmployee(PayrollRunEmployeeId),
        Category VARCHAR(16) NOT NULL, Code VARCHAR(40) NOT NULL, Amount DECIMAL(18,2) NOT NULL, SourceMonth DATE NOT NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_PayrollLine_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL
    );
    CREATE INDEX IX_PayrollLine_1 ON pay.PayrollLine (PayrollRunEmployeeId);
END;
GO

IF OBJECT_ID(N'pay.Payslip', N'U') IS NULL
BEGIN
    CREATE TABLE pay.Payslip (
        PayslipId INT IDENTITY CONSTRAINT PK_Payslip PRIMARY KEY,
        PayrollRunEmployeeId INT NOT NULL REFERENCES pay.PayrollRunEmployee(PayrollRunEmployeeId),
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_Payslip_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL
    );
    CREATE UNIQUE INDEX IX_Payslip_1 ON pay.Payslip (PayrollRunEmployeeId);
END;
GO
-- Review-only policy. Additional tax years require an approved, dated configuration.
IF NOT EXISTS(SELECT 1 FROM pay.PayrollPolicy WHERE EffectiveFrom='20260401')
    INSERT pay.PayrollPolicy(EffectiveFrom,EffectiveTo,IsVerified,CreatedBy,Rules)
    VALUES('20260401','20270331',0,0,N'{
      "WageFloor":50,"DeductionLimit":50,"Eps":8.33,"Edli":0.5,"Admin":0.5,"AdminMinimum":500,
      "DisabilityCeiling":25000,"PtLimit":2500,"LwfMonths":[6,12],"Cess":4,"SavingsLimit":150000,
      "SurchargeThreshold":5000000,"OldAgeBoundary":60,
      "New":{"Standard":75000,"RebateLimit":1200000,"Rebate":60000,"Marginal":true,
        "Bands":[[0,0],[400000,5],[800000,10],[1200000,15],[1600000,20],[2000000,25],[2400000,30]]},
      "Old":{"Standard":50000,"RebateLimit":500000,"Rebate":12500,"Marginal":false,
        "Bands":[[0,0],[250000,5],[500000,20],[1000000,30]]}
    }');
GO
GRANT EXECUTE ON SCHEMA::pay TO app_executor;
GO
CREATE OR ALTER PROCEDURE pay.usp_WriteGuard
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @@TRANCOUNT=0 THROW 50409,'Payroll transaction required.',1;
    DECLARE @Lock INT;
    EXEC @Lock=sys.sp_getapplock @Resource='HRMS.Payroll',@LockOwner='Transaction',@LockMode='Exclusive',@LockTimeout=10000;
    IF @Lock<0 THROW 50409,'Payroll is busy.',1;
END;
GO
DECLARE @Grants TABLE(RoleName NVARCHAR(50),Code NVARCHAR(100),DataScope VARCHAR(4));
INSERT @Grants VALUES
    ('PayrollAdmin','Payroll.Configure','All'),
    ('PayrollAdmin','Salary.Manage','All'),
    ('PayrollAdmin','Tax.Read','All'),
    ('PayrollAdmin','Tax.Review','All'),
    ('PayrollAdmin','Payroll.Read','All'),
    ('PayrollAdmin','Payroll.Export','All'),
    ('PayrollAdmin','Payslip.Publish','All'),
    ('PayrollAdmin','Payslip.Read','All'),
    ('PayrollAdmin','Report.Payroll','All'),
    ('Manager','Tax.Read','Own'),
    ('Manager','Tax.Submit','Own'),
    ('Manager','Payslip.Read','Own'),
    ('Employee','Tax.Read','Own'),
    ('Employee','Tax.Submit','Own'),
    ('Employee','Payslip.Read','Own');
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
