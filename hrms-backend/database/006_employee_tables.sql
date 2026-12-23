SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
-- Binary envelopes are encrypted by the trusted application before calls to SQL.
-- Keys and original documents never enter these tables.

IF OBJECT_ID(N'hr.EmployeeStatutory', N'U') IS NULL
CREATE TABLE hr.EmployeeStatutory (
    EmployeeStatutoryId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_EmployeeStatutory PRIMARY KEY,
    EmployeeId INT NOT NULL CONSTRAINT FK_EmployeeStatutory_Employee REFERENCES hr.Employee (EmployeeId),
    PanCiphertext VARBINARY(1024) NULL,
    AadhaarLast4 VARCHAR(4) NULL,
    UanCiphertext VARBINARY(1024) NULL,
    EsiCiphertext VARBINARY(1024) NULL,
    KeyVersion NVARCHAR(200) NOT NULL,
    EffectiveFrom DATE NOT NULL,
    EffectiveTo DATE NULL,
    CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_EmployeeStatutory_Created DEFAULT SYSUTCDATETIME(),
    CreatedBy INT NOT NULL,
    ModifiedAtUtc DATETIME2(3) NULL,
    ModifiedBy INT NULL,
    RowVer ROWVERSION NOT NULL,
    CONSTRAINT CK_EmployeeStatutory_Dates CHECK (EffectiveTo IS NULL OR EffectiveTo >= EffectiveFrom),
    CONSTRAINT UQ_EmployeeStatutory_Period UNIQUE (EmployeeId, EffectiveFrom),
    CONSTRAINT CK_EmployeeStatutory_Last4 CHECK (AadhaarLast4 IS NULL OR AadhaarLast4 COLLATE Latin1_General_100_BIN2 LIKE '[0-9][0-9][0-9][0-9]')
);
GO

IF OBJECT_ID(N'hr.EmployeeBank', N'U') IS NULL
CREATE TABLE hr.EmployeeBank (
    EmployeeBankId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_EmployeeBank PRIMARY KEY,
    EmployeeId INT NOT NULL CONSTRAINT FK_EmployeeBank_Employee REFERENCES hr.Employee (EmployeeId),
    AccountCiphertext VARBINARY(1024) NOT NULL,
    KeyVersion NVARCHAR(200) NOT NULL,
    BankName NVARCHAR(150) NOT NULL,
    Ifsc NVARCHAR(20) NOT NULL,
    EffectiveFrom DATE NOT NULL,
    EffectiveTo DATE NULL,
    CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_EmployeeBank_Created DEFAULT SYSUTCDATETIME(),
    CreatedBy INT NOT NULL,
    ModifiedAtUtc DATETIME2(3) NULL,
    ModifiedBy INT NULL,
    RowVer ROWVERSION NOT NULL,
    CONSTRAINT CK_EmployeeBank_Dates CHECK (EffectiveTo IS NULL OR EffectiveTo >= EffectiveFrom),
    CONSTRAINT UQ_EmployeeBank_Period UNIQUE (EmployeeId, EffectiveFrom),
    CONSTRAINT CK_EmployeeBank_Ciphertext CHECK (DATALENGTH(AccountCiphertext) > 0)
);
GO

IF OBJECT_ID(N'hr.EmployeeDocument', N'U') IS NULL
CREATE TABLE hr.EmployeeDocument (
    EmployeeDocumentId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_EmployeeDocument PRIMARY KEY,
    EmployeeId INT NOT NULL CONSTRAINT FK_EmployeeDocument_Employee REFERENCES hr.Employee (EmployeeId),
    DocumentType NVARCHAR(80) NOT NULL,
    StorageKey UNIQUEIDENTIFIER NOT NULL,
    IsIdentity BIT NOT NULL,
    ReleasedToEmployee BIT NOT NULL,
    IsDeleted BIT NOT NULL CONSTRAINT DF_EmployeeDocument_Deleted DEFAULT 0,
    CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_EmployeeDocument_Created DEFAULT SYSUTCDATETIME(),
    CreatedBy INT NOT NULL,
    ModifiedAtUtc DATETIME2(3) NULL,
    ModifiedBy INT NULL,
    RowVer ROWVERSION NOT NULL,
    CONSTRAINT UQ_EmployeeDocument_StorageKey UNIQUE (StorageKey)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'hr.EmployeeDocument') AND name = N'IX_EmployeeDocument_EmployeeId')
    CREATE INDEX IX_EmployeeDocument_EmployeeId ON hr.EmployeeDocument (EmployeeId, EmployeeDocumentId);
GO

IF OBJECT_ID(N'hr.EmploymentHistory', N'U') IS NULL
CREATE TABLE hr.EmploymentHistory (
    EmploymentHistoryId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_EmploymentHistory PRIMARY KEY,
    EmployeeId INT NOT NULL CONSTRAINT FK_EmploymentHistory_Employee REFERENCES hr.Employee (EmployeeId),
    LocationId INT NOT NULL CONSTRAINT FK_EmploymentHistory_Location REFERENCES org.Location (LocationId),
    DepartmentId INT NOT NULL CONSTRAINT FK_EmploymentHistory_Department REFERENCES org.Department (DepartmentId),
    DesignationId INT NOT NULL CONSTRAINT FK_EmploymentHistory_Designation REFERENCES org.Designation (DesignationId),
    GradeId INT NULL CONSTRAINT FK_EmploymentHistory_Grade REFERENCES org.Grade (GradeId),
    ManagerId INT NULL CONSTRAINT FK_EmploymentHistory_Manager REFERENCES hr.Employee (EmployeeId),
    EmploymentType VARCHAR(20) NOT NULL,
    EffectiveFrom DATE NOT NULL,
    CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_EmploymentHistory_Created DEFAULT SYSUTCDATETIME(),
    CreatedBy INT NOT NULL,
    ModifiedAtUtc DATETIME2(3) NULL,
    ModifiedBy INT NULL,
    RowVer ROWVERSION NOT NULL,
    CONSTRAINT CK_EmploymentHistory_Manager CHECK (ManagerId <> EmployeeId)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'hr.EmploymentHistory') AND name = N'IX_EmploymentHistory_EmployeeId')
    CREATE INDEX IX_EmploymentHistory_EmployeeId ON hr.EmploymentHistory (EmployeeId, EffectiveFrom);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'hr.EmploymentHistory') AND name = N'IX_EmploymentHistory_LocationId')
    CREATE INDEX IX_EmploymentHistory_LocationId ON hr.EmploymentHistory (LocationId);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'hr.EmploymentHistory') AND name = N'IX_EmploymentHistory_DepartmentId')
    CREATE INDEX IX_EmploymentHistory_DepartmentId ON hr.EmploymentHistory (DepartmentId);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'hr.EmploymentHistory') AND name = N'IX_EmploymentHistory_DesignationId')
    CREATE INDEX IX_EmploymentHistory_DesignationId ON hr.EmploymentHistory (DesignationId);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'hr.EmploymentHistory') AND name = N'IX_EmploymentHistory_GradeId')
    CREATE INDEX IX_EmploymentHistory_GradeId ON hr.EmploymentHistory (GradeId);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'hr.EmploymentHistory') AND name = N'IX_EmploymentHistory_ManagerId')
    CREATE INDEX IX_EmploymentHistory_ManagerId ON hr.EmploymentHistory (ManagerId);
GO

IF OBJECT_ID(N'hr.ExitRequest', N'U') IS NULL
CREATE TABLE hr.ExitRequest (
    ExitRequestId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ExitRequest PRIMARY KEY,
    EmployeeId INT NOT NULL CONSTRAINT FK_ExitRequest_Employee REFERENCES hr.Employee (EmployeeId),
    RequestDate DATE NOT NULL,
    ProposedLastWorkingDate DATE NULL,
    LastWorkingDate DATE NULL,
    ClosedAtUtc DATETIME2(3) NULL,
    CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_ExitRequest_Created DEFAULT SYSUTCDATETIME(),
    CreatedBy INT NOT NULL,
    ModifiedAtUtc DATETIME2(3) NULL,
    ModifiedBy INT NULL,
    RowVer ROWVERSION NOT NULL,
    CONSTRAINT CK_ExitRequest_Closed CHECK (ClosedAtUtc IS NULL OR LastWorkingDate IS NOT NULL)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'hr.ExitRequest') AND name = N'IX_ExitRequest_EmployeeId')
    CREATE INDEX IX_ExitRequest_EmployeeId ON hr.ExitRequest (EmployeeId, RequestDate);
GO

IF OBJECT_ID(N'hr.ClearanceItem', N'U') IS NULL
CREATE TABLE hr.ClearanceItem (
    ClearanceItemId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ClearanceItem PRIMARY KEY,
    ExitRequestId INT NOT NULL CONSTRAINT FK_ClearanceItem_ExitRequest REFERENCES hr.ExitRequest (ExitRequestId),
    AssignedUserId INT NOT NULL CONSTRAINT FK_ClearanceItem_Assignee REFERENCES auth.AppUser (UserId),
    Name NVARCHAR(150) NOT NULL,
    CompletedAtUtc DATETIME2(3) NULL,
    CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_ClearanceItem_Created DEFAULT SYSUTCDATETIME(),
    CreatedBy INT NOT NULL,
    ModifiedAtUtc DATETIME2(3) NULL,
    ModifiedBy INT NULL,
    RowVer ROWVERSION NOT NULL
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'hr.ClearanceItem') AND name = N'IX_ClearanceItem_ExitRequestId')
    CREATE INDEX IX_ClearanceItem_ExitRequestId ON hr.ClearanceItem (ExitRequestId);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'hr.ClearanceItem') AND name = N'IX_ClearanceItem_AssignedUserId')
    CREATE INDEX IX_ClearanceItem_AssignedUserId ON hr.ClearanceItem (AssignedUserId);
GO
