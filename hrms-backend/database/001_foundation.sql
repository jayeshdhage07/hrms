/* 001 Foundation: schemas and core tables. Idempotent.
   Run while connected to the HRMS database (no USE: Azure SQL cannot switch databases). */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
IF SCHEMA_ID(N'org') IS NULL EXEC (N'CREATE SCHEMA org');
GO
IF SCHEMA_ID(N'hr') IS NULL EXEC (N'CREATE SCHEMA hr');
GO
IF SCHEMA_ID(N'auth') IS NULL EXEC (N'CREATE SCHEMA auth');
GO
IF SCHEMA_ID(N'pay') IS NULL EXEC (N'CREATE SCHEMA pay');
GO
IF SCHEMA_ID(N'audit') IS NULL EXEC (N'CREATE SCHEMA audit');
GO

IF OBJECT_ID(N'org.Location', N'U') IS NULL
CREATE TABLE org.Location (
    LocationId   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Location PRIMARY KEY,
    Code         NVARCHAR(20)  NOT NULL CONSTRAINT UQ_Location_Code UNIQUE,
    Name         NVARCHAR(100) NOT NULL,
    City         NVARCHAR(100) NOT NULL,
    StateCode    CHAR(2)       NOT NULL CONSTRAINT DF_Location_State DEFAULT ('MH'),
    IsActive     BIT           NOT NULL CONSTRAINT DF_Location_Active DEFAULT (1),
    CreatedAtUtc DATETIME2(3)  NOT NULL CONSTRAINT DF_Location_Created DEFAULT (SYSUTCDATETIME())
);
GO
IF OBJECT_ID(N'org.Department', N'U') IS NULL
CREATE TABLE org.Department (
    DepartmentId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Department PRIMARY KEY,
    Code         NVARCHAR(20)  NOT NULL CONSTRAINT UQ_Department_Code UNIQUE,
    Name         NVARCHAR(100) NOT NULL,
    IsActive     BIT           NOT NULL CONSTRAINT DF_Department_Active DEFAULT (1)
);
GO
IF OBJECT_ID(N'org.Designation', N'U') IS NULL
CREATE TABLE org.Designation (
    DesignationId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Designation PRIMARY KEY,
    Code          NVARCHAR(20)  NOT NULL CONSTRAINT UQ_Designation_Code UNIQUE,
    Name          NVARCHAR(100) NOT NULL,
    IsActive      BIT           NOT NULL CONSTRAINT DF_Designation_Active DEFAULT (1)
);
GO
IF OBJECT_ID(N'hr.Employee', N'U') IS NULL
CREATE TABLE hr.Employee (
    EmployeeId     INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Employee PRIMARY KEY,
    EmployeeCode   NVARCHAR(20)  NOT NULL CONSTRAINT UQ_Employee_Code UNIQUE,
    FirstName      NVARCHAR(100) NOT NULL,
    LastName       NVARCHAR(100) NOT NULL,
    WorkEmail      NVARCHAR(256) NOT NULL CONSTRAINT UQ_Employee_Email UNIQUE,
    Gender         CHAR(1)       NOT NULL CONSTRAINT CK_Employee_Gender CHECK (Gender IN ('M','F','O')),
    DateOfBirth    DATE          NOT NULL,
    DateOfJoining  DATE          NOT NULL,
    DateOfExit     DATE          NULL,
    EmploymentType VARCHAR(20)   NOT NULL CONSTRAINT CK_Employee_Type
                   CHECK (EmploymentType IN ('Permanent','FixedTerm','Intern','Contract')),
    LocationId     INT NOT NULL CONSTRAINT FK_Employee_Location REFERENCES org.Location (LocationId),
    DepartmentId   INT NOT NULL CONSTRAINT FK_Employee_Department REFERENCES org.Department (DepartmentId),
    DesignationId  INT NOT NULL CONSTRAINT FK_Employee_Designation REFERENCES org.Designation (DesignationId),
    ManagerId      INT NULL CONSTRAINT FK_Employee_Manager REFERENCES hr.Employee (EmployeeId),
    IsDeleted      BIT NOT NULL CONSTRAINT DF_Employee_Deleted DEFAULT (0),
    CreatedAtUtc   DATETIME2(3) NOT NULL CONSTRAINT DF_Employee_Created DEFAULT (SYSUTCDATETIME()),
    CreatedBy      INT          NOT NULL,
    ModifiedAtUtc  DATETIME2(3) NULL,
    ModifiedBy     INT          NULL,
    RowVer         ROWVERSION   NOT NULL,
    CONSTRAINT CK_Employee_Exit CHECK (DateOfExit IS NULL OR DateOfExit >= DateOfJoining)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Employee_Manager' AND object_id = OBJECT_ID(N'hr.Employee'))
    CREATE INDEX IX_Employee_Manager ON hr.Employee (ManagerId);
GO
IF OBJECT_ID(N'auth.AppUser', N'U') IS NULL
CREATE TABLE auth.AppUser (
    UserId           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_AppUser PRIMARY KEY,
    EmployeeId       INT NULL CONSTRAINT FK_AppUser_Employee REFERENCES hr.Employee (EmployeeId),
    Email            NVARCHAR(256) NOT NULL CONSTRAINT UQ_AppUser_Email UNIQUE,
    PasswordHash     NVARCHAR(500) NOT NULL,
    IsActive         BIT NOT NULL CONSTRAINT DF_AppUser_Active DEFAULT (1),
    FailedLoginCount INT NOT NULL CONSTRAINT DF_AppUser_Failed DEFAULT (0),
    LockoutEndUtc    DATETIME2(3) NULL,
    CreatedAtUtc     DATETIME2(3) NOT NULL CONSTRAINT DF_AppUser_Created DEFAULT (SYSUTCDATETIME())
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'UQ_AppUser_Employee' AND object_id = OBJECT_ID(N'auth.AppUser'))
    CREATE UNIQUE INDEX UQ_AppUser_Employee ON auth.AppUser (EmployeeId) WHERE EmployeeId IS NOT NULL;
GO
IF OBJECT_ID(N'auth.Role', N'U') IS NULL
CREATE TABLE auth.Role (
    RoleId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Role PRIMARY KEY,
    Name   NVARCHAR(50) NOT NULL CONSTRAINT UQ_Role_Name UNIQUE
);
GO
IF OBJECT_ID(N'auth.Permission', N'U') IS NULL
CREATE TABLE auth.Permission (
    PermissionId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Permission PRIMARY KEY,
    Code         NVARCHAR(100) NOT NULL CONSTRAINT UQ_Permission_Code UNIQUE
);
GO
IF OBJECT_ID(N'auth.UserRole', N'U') IS NULL
CREATE TABLE auth.UserRole (
    UserId INT NOT NULL CONSTRAINT FK_UserRole_User REFERENCES auth.AppUser (UserId),
    RoleId INT NOT NULL CONSTRAINT FK_UserRole_Role REFERENCES auth.Role (RoleId),
    CONSTRAINT PK_UserRole PRIMARY KEY (UserId, RoleId)
);
GO
IF OBJECT_ID(N'auth.RolePermission', N'U') IS NULL
CREATE TABLE auth.RolePermission (
    RoleId       INT NOT NULL CONSTRAINT FK_RolePermission_Role REFERENCES auth.Role (RoleId),
    PermissionId INT NOT NULL CONSTRAINT FK_RolePermission_Permission REFERENCES auth.Permission (PermissionId),
    CONSTRAINT PK_RolePermission PRIMARY KEY (RoleId, PermissionId)
);
GO
IF OBJECT_ID(N'auth.RefreshToken', N'U') IS NULL
CREATE TABLE auth.RefreshToken (
    RefreshTokenId BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_RefreshToken PRIMARY KEY,
    UserId         INT NOT NULL CONSTRAINT FK_RefreshToken_User REFERENCES auth.AppUser (UserId),
    TokenHash      VARBINARY(32)    NOT NULL CONSTRAINT UQ_RefreshToken_Hash UNIQUE,
    FamilyId       UNIQUEIDENTIFIER NOT NULL,
    ExpiresAtUtc   DATETIME2(3) NOT NULL,
    CreatedAtUtc   DATETIME2(3) NOT NULL CONSTRAINT DF_RefreshToken_Created DEFAULT (SYSUTCDATETIME()),
    RevokedAtUtc   DATETIME2(3) NULL,
    CreatedByIp    NVARCHAR(45) NULL
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_RefreshToken_Family' AND object_id = OBJECT_ID(N'auth.RefreshToken'))
    CREATE INDEX IX_RefreshToken_Family ON auth.RefreshToken (FamilyId);
GO
IF OBJECT_ID(N'audit.AuditLog', N'U') IS NULL
CREATE TABLE audit.AuditLog (
    AuditLogId    BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_AuditLog PRIMARY KEY,
    OccurredAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_AuditLog_At DEFAULT (SYSUTCDATETIME()),
    UserId        INT NULL,
    Action        NVARCHAR(100) NOT NULL,
    EntityName    NVARCHAR(128) NOT NULL,
    EntityId      NVARCHAR(50)  NULL,
    Details       NVARCHAR(MAX) NULL CONSTRAINT CK_AuditLog_Json CHECK (Details IS NULL OR ISJSON(Details) = 1)
);
GO
IF OBJECT_ID(N'pay.StatutoryRate', N'U') IS NULL
CREATE TABLE pay.StatutoryRate (
    StatutoryRateId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_StatutoryRate PRIMARY KEY,
    RuleCode        VARCHAR(30) NOT NULL,
    StateCode       CHAR(2)     NULL,            -- NULL = all India
    Gender          CHAR(1)     NULL,            -- NULL = any
    SlabFrom        DECIMAL(18,2) NOT NULL CONSTRAINT DF_StatutoryRate_From DEFAULT (0),
    SlabTo          DECIMAL(18,2) NULL,
    ApplicableMonth TINYINT       NULL,          -- NULL = every month
    EmployeeAmount  DECIMAL(18,2) NULL,
    EmployerAmount  DECIMAL(18,2) NULL,
    EmployeePercent DECIMAL(9,4)  NULL,
    EmployerPercent DECIMAL(9,4)  NULL,
    WageCeiling     DECIMAL(18,2) NULL,
    EffectiveFrom   DATE NOT NULL,
    EffectiveTo     DATE NULL,
    CONSTRAINT UQ_StatutoryRate UNIQUE (RuleCode, StateCode, Gender, SlabFrom, ApplicableMonth, EffectiveFrom)
);
GO
