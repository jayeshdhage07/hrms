SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
-- Historical creation actors may be unknown. New master writes always supply the actor.
IF COL_LENGTH(N'org.Location', N'CreatedBy') IS NULL
    ALTER TABLE org.Location ADD CreatedBy INT NULL;
IF COL_LENGTH(N'org.Location', N'ModifiedAtUtc') IS NULL
    ALTER TABLE org.Location ADD ModifiedAtUtc DATETIME2(3) NULL;
IF COL_LENGTH(N'org.Location', N'ModifiedBy') IS NULL
    ALTER TABLE org.Location ADD ModifiedBy INT NULL;
IF COL_LENGTH(N'org.Location', N'RowVer') IS NULL
    ALTER TABLE org.Location ADD RowVer ROWVERSION NOT NULL;
GO
IF COL_LENGTH(N'org.Department', N'CreatedAtUtc') IS NULL
    ALTER TABLE org.Department ADD CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_Department_Created DEFAULT SYSUTCDATETIME();
IF COL_LENGTH(N'org.Department', N'CreatedBy') IS NULL
    ALTER TABLE org.Department ADD CreatedBy INT NULL;
IF COL_LENGTH(N'org.Department', N'ModifiedAtUtc') IS NULL
    ALTER TABLE org.Department ADD ModifiedAtUtc DATETIME2(3) NULL;
IF COL_LENGTH(N'org.Department', N'ModifiedBy') IS NULL
    ALTER TABLE org.Department ADD ModifiedBy INT NULL;
IF COL_LENGTH(N'org.Department', N'RowVer') IS NULL
    ALTER TABLE org.Department ADD RowVer ROWVERSION NOT NULL;
GO
IF COL_LENGTH(N'org.Designation', N'CreatedAtUtc') IS NULL
    ALTER TABLE org.Designation ADD CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_Designation_Created DEFAULT SYSUTCDATETIME();
IF COL_LENGTH(N'org.Designation', N'CreatedBy') IS NULL
    ALTER TABLE org.Designation ADD CreatedBy INT NULL;
IF COL_LENGTH(N'org.Designation', N'ModifiedAtUtc') IS NULL
    ALTER TABLE org.Designation ADD ModifiedAtUtc DATETIME2(3) NULL;
IF COL_LENGTH(N'org.Designation', N'ModifiedBy') IS NULL
    ALTER TABLE org.Designation ADD ModifiedBy INT NULL;
IF COL_LENGTH(N'org.Designation', N'RowVer') IS NULL
    ALTER TABLE org.Designation ADD RowVer ROWVERSION NOT NULL;
GO
IF COL_LENGTH(N'pay.StatutoryRate', N'CreatedAtUtc') IS NULL
    ALTER TABLE pay.StatutoryRate ADD CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_StatutoryRate_Created DEFAULT SYSUTCDATETIME();
IF COL_LENGTH(N'pay.StatutoryRate', N'CreatedBy') IS NULL
    ALTER TABLE pay.StatutoryRate ADD CreatedBy INT NULL;
IF COL_LENGTH(N'pay.StatutoryRate', N'ModifiedAtUtc') IS NULL
    ALTER TABLE pay.StatutoryRate ADD ModifiedAtUtc DATETIME2(3) NULL;
IF COL_LENGTH(N'pay.StatutoryRate', N'ModifiedBy') IS NULL
    ALTER TABLE pay.StatutoryRate ADD ModifiedBy INT NULL;
IF COL_LENGTH(N'pay.StatutoryRate', N'RowVer') IS NULL
    ALTER TABLE pay.StatutoryRate ADD RowVer ROWVERSION NOT NULL;
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'hr.Employee') AND name = N'IX_Employee_DepartmentId')
    CREATE INDEX IX_Employee_DepartmentId ON hr.Employee (DepartmentId);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'hr.Employee') AND name = N'IX_Employee_LocationId')
    CREATE INDEX IX_Employee_LocationId ON hr.Employee (LocationId);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'hr.Employee') AND name = N'IX_Employee_DesignationId')
    CREATE INDEX IX_Employee_DesignationId ON hr.Employee (DesignationId);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'auth.UserRole') AND name = N'IX_UserRole_RoleId')
    CREATE INDEX IX_UserRole_RoleId ON auth.UserRole (RoleId);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'auth.RolePermission') AND name = N'IX_RolePermission_PermissionId')
    CREATE INDEX IX_RolePermission_PermissionId ON auth.RolePermission (PermissionId);
GO
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'auth.RefreshToken') AND name = N'IX_RefreshToken_UserId')
    CREATE INDEX IX_RefreshToken_UserId ON auth.RefreshToken (UserId);
GO
IF OBJECT_ID(N'pay.CK_StatutoryRate_Range', N'C') IS NULL
    ALTER TABLE pay.StatutoryRate WITH CHECK ADD CONSTRAINT CK_StatutoryRate_Range CHECK (
        (EffectiveTo IS NULL OR EffectiveTo >= EffectiveFrom)
        AND (SlabTo IS NULL OR SlabTo >= SlabFrom)
        AND (ApplicableMonth IS NULL OR ApplicableMonth BETWEEN 1 AND 12));
GO
IF OBJECT_ID(N'hr.CK_Employee_Manager', N'C') IS NULL
    ALTER TABLE hr.Employee WITH CHECK ADD CONSTRAINT CK_Employee_Manager CHECK (
        ManagerId IS NULL OR ManagerId <> EmployeeId);
GO
IF OBJECT_ID(N'hr.CK_Employee_Birth', N'C') IS NULL
    ALTER TABLE hr.Employee WITH CHECK ADD CONSTRAINT CK_Employee_Birth CHECK (
        DateOfBirth < DateOfJoining);
GO
