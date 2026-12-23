SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO

IF OBJECT_ID(N'org.Company', N'U') IS NULL
CREATE TABLE org.Company (
    CompanyId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Company PRIMARY KEY,
    LegalName NVARCHAR(200) NOT NULL,
    RegisteredAddress NVARCHAR(500) NULL,
    Singleton AS CONVERT(TINYINT, 1) PERSISTED,
    CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_Company_Created DEFAULT SYSUTCDATETIME(),
    CreatedBy INT NOT NULL,
    ModifiedAtUtc DATETIME2(3) NULL,
    ModifiedBy INT NULL,
    RowVer ROWVERSION NOT NULL,
    CONSTRAINT UQ_Company_Singleton UNIQUE (Singleton)
);
GO

IF OBJECT_ID(N'org.Grade', N'U') IS NULL
CREATE TABLE org.Grade (
    GradeId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Grade PRIMARY KEY,
    Code NVARCHAR(20) NOT NULL,
    Name NVARCHAR(100) NOT NULL,
    IsActive BIT NOT NULL,
    CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_Grade_Created DEFAULT SYSUTCDATETIME(),
    CreatedBy INT NOT NULL,
    ModifiedAtUtc DATETIME2(3) NULL,
    ModifiedBy INT NULL,
    RowVer ROWVERSION NOT NULL,
    CONSTRAINT UQ_Grade_Code UNIQUE (Code)
);
GO

IF OBJECT_ID(N'org.Shift', N'U') IS NULL
CREATE TABLE org.Shift (
    ShiftId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Shift PRIMARY KEY,
    Code NVARCHAR(20) NOT NULL,
    Name NVARCHAR(100) NOT NULL,
    StartTime TIME(0) NOT NULL,
    EndTime TIME(0) NOT NULL,
    EndsNextDay BIT NOT NULL,
    WeeklyOffMask TINYINT NULL,
    IsActive BIT NOT NULL,
    CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_Shift_Created DEFAULT SYSUTCDATETIME(),
    CreatedBy INT NOT NULL,
    ModifiedAtUtc DATETIME2(3) NULL,
    ModifiedBy INT NULL,
    RowVer ROWVERSION NOT NULL,
    CONSTRAINT UQ_Shift_Code UNIQUE (Code),
    CONSTRAINT CK_Shift_Time CHECK (EndsNextDay = 1 OR EndTime > StartTime),
    CONSTRAINT CK_Shift_WeeklyOff CHECK (WeeklyOffMask <= 127)
);
GO
IF COL_LENGTH(N'hr.Employee', N'GradeId') IS NULL
    ALTER TABLE hr.Employee ADD GradeId INT NULL CONSTRAINT FK_Employee_Grade REFERENCES org.Grade (GradeId);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'hr.Employee') AND name = N'IX_Employee_GradeId')
    CREATE INDEX IX_Employee_GradeId ON hr.Employee (GradeId);
GO

IF OBJECT_ID(N'org.HolidayCalendar', N'U') IS NULL
CREATE TABLE org.HolidayCalendar (
    HolidayCalendarId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_HolidayCalendar PRIMARY KEY,
    LocationId INT NOT NULL CONSTRAINT FK_HolidayCalendar_Location REFERENCES org.Location (LocationId),
    Name NVARCHAR(100) NOT NULL,
    EffectiveFrom DATE NOT NULL,
    EffectiveTo DATE NULL,
    IsActive BIT NOT NULL,
    CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_HolidayCalendar_Created DEFAULT SYSUTCDATETIME(),
    CreatedBy INT NOT NULL,
    ModifiedAtUtc DATETIME2(3) NULL,
    ModifiedBy INT NULL,
    RowVer ROWVERSION NOT NULL,
    CONSTRAINT CK_HolidayCalendar_Dates CHECK (EffectiveTo IS NULL OR EffectiveTo >= EffectiveFrom),
    CONSTRAINT UQ_HolidayCalendar_Name UNIQUE (LocationId, Name, EffectiveFrom)
);
GO

IF OBJECT_ID(N'org.Holiday', N'U') IS NULL
CREATE TABLE org.Holiday (
    HolidayId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Holiday PRIMARY KEY,
    HolidayCalendarId INT NOT NULL CONSTRAINT FK_Holiday_HolidayCalendar REFERENCES org.HolidayCalendar (HolidayCalendarId),
    HolidayDate DATE NOT NULL,
    Name NVARCHAR(100) NOT NULL,
    IsActive BIT NOT NULL,
    CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_Holiday_Created DEFAULT SYSUTCDATETIME(),
    CreatedBy INT NOT NULL,
    ModifiedAtUtc DATETIME2(3) NULL,
    ModifiedBy INT NULL,
    RowVer ROWVERSION NOT NULL,
    CONSTRAINT UQ_Holiday_CalendarDateName UNIQUE (HolidayCalendarId, HolidayDate, Name)
);
GO

IF OBJECT_ID(N'org.ShiftAssignment', N'U') IS NULL
CREATE TABLE org.ShiftAssignment (
    ShiftAssignmentId INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ShiftAssignment PRIMARY KEY,
    EmployeeId INT NOT NULL CONSTRAINT FK_ShiftAssignment_Employee REFERENCES hr.Employee (EmployeeId),
    ShiftId INT NOT NULL CONSTRAINT FK_ShiftAssignment_Shift REFERENCES org.Shift (ShiftId),
    EffectiveFrom DATE NOT NULL,
    EffectiveTo DATE NULL,
    IsActive BIT NOT NULL,
    CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_ShiftAssignment_Created DEFAULT SYSUTCDATETIME(),
    CreatedBy INT NOT NULL,
    ModifiedAtUtc DATETIME2(3) NULL,
    ModifiedBy INT NULL,
    RowVer ROWVERSION NOT NULL,
    CONSTRAINT CK_ShiftAssignment_Dates CHECK (EffectiveTo IS NULL OR EffectiveTo >= EffectiveFrom)
);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'org.ShiftAssignment') AND name = N'IX_ShiftAssignment_EmployeeId')
    CREATE INDEX IX_ShiftAssignment_EmployeeId ON org.ShiftAssignment (EmployeeId, EffectiveFrom);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'org.ShiftAssignment') AND name = N'IX_ShiftAssignment_ShiftId')
    CREATE INDEX IX_ShiftAssignment_ShiftId ON org.ShiftAssignment (ShiftId);
GO
