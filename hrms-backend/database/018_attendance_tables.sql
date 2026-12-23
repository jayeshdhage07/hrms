SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
IF SCHEMA_ID(N'att') IS NULL EXEC(N'CREATE SCHEMA att');
IF SCHEMA_ID(N'lv') IS NULL EXEC(N'CREATE SCHEMA lv');
GO

IF OBJECT_ID(N'att.PeriodLock', N'U') IS NULL
BEGIN
    CREATE TABLE att.PeriodLock (
        PeriodLockId INT IDENTITY CONSTRAINT PK_PeriodLock PRIMARY KEY,
        MonthStart DATE NOT NULL, IsLocked BIT NOT NULL, PayrollUsed BIT NOT NULL, UnlockReason NVARCHAR(300) NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_PeriodLock_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL,
        CONSTRAINT CK_PeriodLock_Date CHECK (DAY(MonthStart)=1 AND (PayrollUsed=0 OR IsLocked=1))
    );
    CREATE UNIQUE INDEX IX_PeriodLock_1 ON att.PeriodLock (MonthStart) WHERE IsLocked=1;
END;
GO

IF OBJECT_ID(N'att.AttendancePunch', N'U') IS NULL
BEGIN
    CREATE TABLE att.AttendancePunch (
        AttendancePunchId INT IDENTITY CONSTRAINT PK_AttendancePunch PRIMARY KEY,
        EmployeeId INT NOT NULL REFERENCES hr.Employee(EmployeeId), WorkDate DATE NOT NULL, AtUtc DATETIME2(3) NOT NULL,
        Direction VARCHAR(3) NOT NULL, Source VARCHAR(10) NOT NULL, DeviceId NVARCHAR(60) NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_AttendancePunch_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL,
        CONSTRAINT CK_AttendancePunch_Direction CHECK (Direction IN ('IN','OUT'))
    );
    CREATE UNIQUE INDEX IX_AttendancePunch_1 ON att.AttendancePunch (EmployeeId, AtUtc, Direction);
    CREATE INDEX IX_AttendancePunch_2 ON att.AttendancePunch (EmployeeId, WorkDate);
END;
GO

IF OBJECT_ID(N'att.RegularizationRequest', N'U') IS NULL
BEGIN
    CREATE TABLE att.RegularizationRequest (
        RegularizationRequestId INT IDENTITY CONSTRAINT PK_RegularizationRequest PRIMARY KEY,
        EmployeeId INT NOT NULL REFERENCES hr.Employee(EmployeeId), WorkDate DATE NOT NULL, InUtc DATETIME2(3) NOT NULL, OutUtc DATETIME2(3) NOT NULL,
        Status VARCHAR(10) NOT NULL, Reason NVARCHAR(300) NOT NULL, DecidedBy INT NULL, DecidedAtUtc DATETIME2(3) NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_RegularizationRequest_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL,
        CONSTRAINT CK_RegularizationRequest_Times CHECK (InUtc < OutUtc)
    );
    CREATE INDEX IX_RegularizationRequest_1 ON att.RegularizationRequest (EmployeeId, WorkDate, Status);
END;
GO

IF OBJECT_ID(N'att.AttendanceDay', N'U') IS NULL
BEGIN
    CREATE TABLE att.AttendanceDay (
        AttendanceDayId INT IDENTITY CONSTRAINT PK_AttendanceDay PRIMARY KEY,
        EmployeeId INT NOT NULL REFERENCES hr.Employee(EmployeeId), WorkDate DATE NOT NULL, ShiftId INT NOT NULL REFERENCES org.Shift(ShiftId),
        LocationId INT NOT NULL REFERENCES org.Location(LocationId), PeriodLockId INT NOT NULL REFERENCES att.PeriodLock(PeriodLockId),
        ShiftName NVARCHAR(100) NOT NULL, StartTime TIME(0) NOT NULL, EndTime TIME(0) NOT NULL, IsOff BIT NOT NULL, IsHoliday BIT NOT NULL,
        InUtc DATETIME2(3) NULL, OutUtc DATETIME2(3) NULL, WorkedMinutes INT NOT NULL, LeaveDays DECIMAL(4,2) NOT NULL, Status VARCHAR(30) NOT NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_AttendanceDay_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NOT NULL, ModifiedAtUtc DATETIME2(3) NULL, ModifiedBy INT NULL,
        RowVer ROWVERSION NOT NULL
    );
    CREATE UNIQUE INDEX IX_AttendanceDay_1 ON att.AttendanceDay (PeriodLockId,EmployeeId,WorkDate);
    CREATE INDEX IX_AttendanceDay_2 ON att.AttendanceDay (EmployeeId,WorkDate);
    CREATE INDEX IX_AttendanceDay_3 ON att.AttendanceDay (ShiftId);
    CREATE INDEX IX_AttendanceDay_4 ON att.AttendanceDay (LocationId);
END;
GO
