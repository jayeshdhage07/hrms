SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
IF OBJECT_ID(N'lv.LeaveType', N'U') IS NULL
BEGIN
    CREATE TABLE lv.LeaveType (
        LeaveTypeId INT IDENTITY CONSTRAINT PK_LeaveType PRIMARY KEY,
        Code NVARCHAR(20) NOT NULL, Name NVARCHAR(100) NOT NULL, IsPaid BIT NOT NULL, IsActive BIT NOT NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_LeaveType_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL
    );
    CREATE UNIQUE INDEX IX_LeaveType_1 ON lv.LeaveType (Code);
END;
GO

IF OBJECT_ID(N'lv.LeavePolicy', N'U') IS NULL
BEGIN
    CREATE TABLE lv.LeavePolicy (
        LeavePolicyId INT IDENTITY CONSTRAINT PK_LeavePolicy PRIMARY KEY,
        LeaveTypeId INT NOT NULL REFERENCES lv.LeaveType(LeaveTypeId), LocationId INT NOT NULL REFERENCES org.Location(LocationId),
        EffectiveFrom DATE NOT NULL, EffectiveTo DATE NULL, YearStartMonth INT NOT NULL,
        Frequency VARCHAR(10) NOT NULL, AnnualDays DECIMAL(9,2) NOT NULL, Prorate BIT NOT NULL, EligibilityDays INT NOT NULL,
        CarryLimit DECIMAL(9,2) NOT NULL, AllowHalf BIT NOT NULL, Sandwich BIT NOT NULL, NegativeLimit DECIMAL(9,2) NOT NULL,
        MinDays DECIMAL(9,2) NOT NULL, MaxDays DECIMAL(9,2) NOT NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_LeavePolicy_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL,
        CONSTRAINT CK_LeavePolicy_Values CHECK (YearStartMonth BETWEEN 1 AND 12 AND Frequency IN ('Monthly','Yearly','Manual')
        AND AnnualDays>=0 AND CarryLimit>=0 AND EligibilityDays BETWEEN 0 AND 36500 AND NegativeLimit>=0
        AND MinDays>0 AND MaxDays>=MinDays AND EffectiveTo>=EffectiveFrom)
    );
    CREATE UNIQUE INDEX IX_LeavePolicy_1 ON lv.LeavePolicy (LeaveTypeId,LocationId,EffectiveFrom);
    CREATE INDEX IX_LeavePolicy_2 ON lv.LeavePolicy (LocationId);
END;
GO

IF OBJECT_ID(N'lv.LeaveRequest', N'U') IS NULL
BEGIN
    CREATE TABLE lv.LeaveRequest (
        LeaveRequestId INT IDENTITY CONSTRAINT PK_LeaveRequest PRIMARY KEY,
        EmployeeId INT NOT NULL REFERENCES hr.Employee(EmployeeId), LeavePolicyId INT NOT NULL REFERENCES lv.LeavePolicy(LeavePolicyId),
        FromDate DATE NOT NULL, ToDate DATE NOT NULL, Portion VARCHAR(4) NOT NULL, Units DECIMAL(9,2) NOT NULL,
        Status VARCHAR(10) NOT NULL, Reason NVARCHAR(300) NOT NULL, DecidedBy INT NULL, DecidedAtUtc DATETIME2(3) NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_LeaveRequest_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL
    );
    CREATE INDEX IX_LeaveRequest_1 ON lv.LeaveRequest (EmployeeId,FromDate,ToDate);
    CREATE INDEX IX_LeaveRequest_2 ON lv.LeaveRequest (LeavePolicyId);
END;
GO

IF OBJECT_ID(N'lv.LeaveDay', N'U') IS NULL
BEGIN
    CREATE TABLE lv.LeaveDay (
        LeaveDayId INT IDENTITY CONSTRAINT PK_LeaveDay PRIMARY KEY,
        LeaveRequestId INT NOT NULL REFERENCES lv.LeaveRequest(LeaveRequestId), WorkDate DATE NOT NULL,
        Slots TINYINT NOT NULL, Units DECIMAL(4,2) NOT NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_LeaveDay_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL
    );
    CREATE UNIQUE INDEX IX_LeaveDay_1 ON lv.LeaveDay (LeaveRequestId,WorkDate);
    CREATE INDEX IX_LeaveDay_2 ON lv.LeaveDay (WorkDate);
END;
GO

IF OBJECT_ID(N'lv.LeaveLedger', N'U') IS NULL
BEGIN
    CREATE TABLE lv.LeaveLedger (
        LeaveLedgerId INT IDENTITY CONSTRAINT PK_LeaveLedger PRIMARY KEY,
        EmployeeId INT NOT NULL REFERENCES hr.Employee(EmployeeId), LeaveTypeId INT NOT NULL REFERENCES lv.LeaveType(LeaveTypeId), 
        EntryDate DATE NOT NULL, Kind VARCHAR(16) NOT NULL, Amount DECIMAL(9,2) NOT NULL, Reason NVARCHAR(300) NULL,
        LeaveRequestId INT NULL REFERENCES lv.LeaveRequest(LeaveRequestId), LeavePolicyId INT NULL REFERENCES lv.LeavePolicy(LeavePolicyId),
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_LeaveLedger_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL
    );
    CREATE INDEX IX_LeaveLedger_1 ON lv.LeaveLedger (EmployeeId,LeaveTypeId,EntryDate);
    CREATE INDEX IX_LeaveLedger_2 ON lv.LeaveLedger (LeaveRequestId);
    CREATE INDEX IX_LeaveLedger_3 ON lv.LeaveLedger (LeavePolicyId);
END;
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('lv.LeaveLedger') AND name='UQ_LeaveLedger_Post')
    CREATE UNIQUE INDEX UQ_LeaveLedger_Post ON lv.LeaveLedger(EmployeeId,LeaveTypeId,EntryDate,Kind)
    WHERE Kind IN ('Accrual','Expiry');
GO
