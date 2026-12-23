SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
-- Reference masters are deactivated through Update. No physical deletes.
-- WeeklyOffMask stores one bit per day starting at Monday. NULL means unconfigured.
CREATE OR ALTER PROCEDURE org.usp_Company_Get
    @ActorUserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Read';
    SELECT CompanyId, LegalName, RegisteredAddress, RowVer
    FROM org.Company;
    IF @@ROWCOUNT = 0 THROW 50404, 'Record not found.', 1;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Company_Create
    @ActorUserId INT,
    @LegalName NVARCHAR(200),
    @RegisteredAddress NVARCHAR(500)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
        IF NULLIF(TRIM(@LegalName), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        IF EXISTS (SELECT 1 FROM org.Company WITH (UPDLOCK, HOLDLOCK))
            THROW 50409, 'Company already exists.', 1;
        INSERT INTO org.Company (LegalName, RegisteredAddress, CreatedBy)
        VALUES (@LegalName, @RegisteredAddress, @ActorUserId);
        DECLARE @CompanyId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'org.Company', CONVERT(NVARCHAR(50), @CompanyId));
        SELECT CompanyId, RowVer FROM org.Company WHERE CompanyId = @CompanyId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Company_Update
    @ActorUserId INT,
    @CompanyId INT,
    @RowVer BINARY(8),
    @LegalName NVARCHAR(200),
    @RegisteredAddress NVARCHAR(500)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
        IF NOT EXISTS (SELECT 1 FROM org.Company WITH (UPDLOCK, HOLDLOCK) WHERE CompanyId = @CompanyId)
            THROW 50404, 'Record not found.', 1;
        IF NULLIF(TRIM(@LegalName), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        UPDATE org.Company SET
            LegalName = @LegalName,
            RegisteredAddress = @RegisteredAddress,
            ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE CompanyId = @CompanyId AND RowVer = @RowVer;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Update', N'org.Company', CONVERT(NVARCHAR(50), @CompanyId));
        SELECT CompanyId, RowVer FROM org.Company WHERE CompanyId = @CompanyId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Location_Search
    @ActorUserId INT,
    @Search NVARCHAR(100) = NULL,
    @IsActive BIT = NULL,
    @PageNumber INT = 1,
    @PageSize INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Read';
    SET @PageNumber = CASE WHEN @PageNumber > 0 THEN @PageNumber ELSE 1 END;
    SET @PageSize = CASE WHEN @PageSize > 100 THEN 100 WHEN @PageSize > 0 THEN @PageSize ELSE 20 END;
    SELECT LocationId, Code, Name, City, StateCode, IsActive, RowVer, COUNT(*) OVER () AS TotalCount
    FROM org.Location
    WHERE (@IsActive IS NULL OR IsActive = @IsActive)
      AND (@Search IS NULL OR Name LIKE @Search + N'%' OR Code LIKE @Search + N'%')
    ORDER BY Name, LocationId
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Location_Get
    @ActorUserId INT,
    @LocationId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Read';
    SELECT LocationId, Code, Name, City, StateCode, IsActive, RowVer
    FROM org.Location WHERE LocationId = @LocationId;
    IF @@ROWCOUNT = 0 THROW 50404, 'Record not found.', 1;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Location_Create
    @ActorUserId INT,
    @Code NVARCHAR(20),
    @Name NVARCHAR(100),
    @City NVARCHAR(100),
    @StateCode CHAR(2),
    @IsActive BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
        IF NULLIF(TRIM(@Code), N'') IS NULL
            OR NULLIF(TRIM(@Name), N'') IS NULL
            OR NULLIF(TRIM(@City), N'') IS NULL
            OR NULLIF(TRIM(@StateCode), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        INSERT INTO org.Location (Code, Name, City, StateCode, IsActive, CreatedBy)
        VALUES (@Code, @Name, @City, @StateCode, @IsActive, @ActorUserId);
        DECLARE @LocationId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'org.Location', CONVERT(NVARCHAR(50), @LocationId));
        SELECT LocationId, RowVer FROM org.Location WHERE LocationId = @LocationId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Location_Update
    @ActorUserId INT,
    @LocationId INT,
    @RowVer BINARY(8),
    @Code NVARCHAR(20),
    @Name NVARCHAR(100),
    @City NVARCHAR(100),
    @StateCode CHAR(2),
    @IsActive BIT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
        IF NOT EXISTS (SELECT 1 FROM org.Location WITH (UPDLOCK, HOLDLOCK) WHERE LocationId = @LocationId)
            THROW 50404, 'Record not found.', 1;
        IF NULLIF(TRIM(@Code), N'') IS NULL
            OR NULLIF(TRIM(@Name), N'') IS NULL
            OR NULLIF(TRIM(@City), N'') IS NULL
            OR NULLIF(TRIM(@StateCode), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        UPDATE org.Location SET
            Code = @Code,
            Name = @Name,
            City = @City,
            StateCode = @StateCode,
            IsActive = @IsActive,
            ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE LocationId = @LocationId AND RowVer = @RowVer;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Update', N'org.Location', CONVERT(NVARCHAR(50), @LocationId));
        SELECT LocationId, RowVer FROM org.Location WHERE LocationId = @LocationId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Department_Search
    @ActorUserId INT,
    @Search NVARCHAR(100) = NULL,
    @IsActive BIT = NULL,
    @PageNumber INT = 1,
    @PageSize INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Read';
    SET @PageNumber = CASE WHEN @PageNumber > 0 THEN @PageNumber ELSE 1 END;
    SET @PageSize = CASE WHEN @PageSize > 100 THEN 100 WHEN @PageSize > 0 THEN @PageSize ELSE 20 END;
    SELECT DepartmentId, Code, Name, IsActive, RowVer, COUNT(*) OVER () AS TotalCount
    FROM org.Department
    WHERE (@IsActive IS NULL OR IsActive = @IsActive)
      AND (@Search IS NULL OR Name LIKE @Search + N'%' OR Code LIKE @Search + N'%')
    ORDER BY Name, DepartmentId
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Department_Get
    @ActorUserId INT,
    @DepartmentId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Read';
    SELECT DepartmentId, Code, Name, IsActive, RowVer
    FROM org.Department WHERE DepartmentId = @DepartmentId;
    IF @@ROWCOUNT = 0 THROW 50404, 'Record not found.', 1;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Department_Create
    @ActorUserId INT,
    @Code NVARCHAR(20),
    @Name NVARCHAR(100),
    @IsActive BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
        IF NULLIF(TRIM(@Code), N'') IS NULL
            OR NULLIF(TRIM(@Name), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        INSERT INTO org.Department (Code, Name, IsActive, CreatedBy)
        VALUES (@Code, @Name, @IsActive, @ActorUserId);
        DECLARE @DepartmentId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'org.Department', CONVERT(NVARCHAR(50), @DepartmentId));
        SELECT DepartmentId, RowVer FROM org.Department WHERE DepartmentId = @DepartmentId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Department_Update
    @ActorUserId INT,
    @DepartmentId INT,
    @RowVer BINARY(8),
    @Code NVARCHAR(20),
    @Name NVARCHAR(100),
    @IsActive BIT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
        IF NOT EXISTS (SELECT 1 FROM org.Department WITH (UPDLOCK, HOLDLOCK) WHERE DepartmentId = @DepartmentId)
            THROW 50404, 'Record not found.', 1;
        IF NULLIF(TRIM(@Code), N'') IS NULL
            OR NULLIF(TRIM(@Name), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        UPDATE org.Department SET
            Code = @Code,
            Name = @Name,
            IsActive = @IsActive,
            ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE DepartmentId = @DepartmentId AND RowVer = @RowVer;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Update', N'org.Department', CONVERT(NVARCHAR(50), @DepartmentId));
        SELECT DepartmentId, RowVer FROM org.Department WHERE DepartmentId = @DepartmentId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Designation_Search
    @ActorUserId INT,
    @Search NVARCHAR(100) = NULL,
    @IsActive BIT = NULL,
    @PageNumber INT = 1,
    @PageSize INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Read';
    SET @PageNumber = CASE WHEN @PageNumber > 0 THEN @PageNumber ELSE 1 END;
    SET @PageSize = CASE WHEN @PageSize > 100 THEN 100 WHEN @PageSize > 0 THEN @PageSize ELSE 20 END;
    SELECT DesignationId, Code, Name, IsActive, RowVer, COUNT(*) OVER () AS TotalCount
    FROM org.Designation
    WHERE (@IsActive IS NULL OR IsActive = @IsActive)
      AND (@Search IS NULL OR Name LIKE @Search + N'%' OR Code LIKE @Search + N'%')
    ORDER BY Name, DesignationId
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Designation_Get
    @ActorUserId INT,
    @DesignationId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Read';
    SELECT DesignationId, Code, Name, IsActive, RowVer
    FROM org.Designation WHERE DesignationId = @DesignationId;
    IF @@ROWCOUNT = 0 THROW 50404, 'Record not found.', 1;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Designation_Create
    @ActorUserId INT,
    @Code NVARCHAR(20),
    @Name NVARCHAR(100),
    @IsActive BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
        IF NULLIF(TRIM(@Code), N'') IS NULL
            OR NULLIF(TRIM(@Name), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        INSERT INTO org.Designation (Code, Name, IsActive, CreatedBy)
        VALUES (@Code, @Name, @IsActive, @ActorUserId);
        DECLARE @DesignationId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'org.Designation', CONVERT(NVARCHAR(50), @DesignationId));
        SELECT DesignationId, RowVer FROM org.Designation WHERE DesignationId = @DesignationId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Designation_Update
    @ActorUserId INT,
    @DesignationId INT,
    @RowVer BINARY(8),
    @Code NVARCHAR(20),
    @Name NVARCHAR(100),
    @IsActive BIT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
        IF NOT EXISTS (SELECT 1 FROM org.Designation WITH (UPDLOCK, HOLDLOCK) WHERE DesignationId = @DesignationId)
            THROW 50404, 'Record not found.', 1;
        IF NULLIF(TRIM(@Code), N'') IS NULL
            OR NULLIF(TRIM(@Name), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        UPDATE org.Designation SET
            Code = @Code,
            Name = @Name,
            IsActive = @IsActive,
            ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE DesignationId = @DesignationId AND RowVer = @RowVer;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Update', N'org.Designation', CONVERT(NVARCHAR(50), @DesignationId));
        SELECT DesignationId, RowVer FROM org.Designation WHERE DesignationId = @DesignationId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Grade_Search
    @ActorUserId INT,
    @Search NVARCHAR(100) = NULL,
    @IsActive BIT = NULL,
    @PageNumber INT = 1,
    @PageSize INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Read';
    SET @PageNumber = CASE WHEN @PageNumber > 0 THEN @PageNumber ELSE 1 END;
    SET @PageSize = CASE WHEN @PageSize > 100 THEN 100 WHEN @PageSize > 0 THEN @PageSize ELSE 20 END;
    SELECT GradeId, Code, Name, IsActive, RowVer, COUNT(*) OVER () AS TotalCount
    FROM org.Grade
    WHERE (@IsActive IS NULL OR IsActive = @IsActive)
      AND (@Search IS NULL OR Name LIKE @Search + N'%' OR Code LIKE @Search + N'%')
    ORDER BY Name, GradeId
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Grade_Get
    @ActorUserId INT,
    @GradeId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Read';
    SELECT GradeId, Code, Name, IsActive, RowVer
    FROM org.Grade WHERE GradeId = @GradeId;
    IF @@ROWCOUNT = 0 THROW 50404, 'Record not found.', 1;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Grade_Create
    @ActorUserId INT,
    @Code NVARCHAR(20),
    @Name NVARCHAR(100),
    @IsActive BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
        IF NULLIF(TRIM(@Code), N'') IS NULL
            OR NULLIF(TRIM(@Name), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        INSERT INTO org.Grade (Code, Name, IsActive, CreatedBy)
        VALUES (@Code, @Name, @IsActive, @ActorUserId);
        DECLARE @GradeId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'org.Grade', CONVERT(NVARCHAR(50), @GradeId));
        SELECT GradeId, RowVer FROM org.Grade WHERE GradeId = @GradeId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Grade_Update
    @ActorUserId INT,
    @GradeId INT,
    @RowVer BINARY(8),
    @Code NVARCHAR(20),
    @Name NVARCHAR(100),
    @IsActive BIT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
        IF NOT EXISTS (SELECT 1 FROM org.Grade WITH (UPDLOCK, HOLDLOCK) WHERE GradeId = @GradeId)
            THROW 50404, 'Record not found.', 1;
        IF NULLIF(TRIM(@Code), N'') IS NULL
            OR NULLIF(TRIM(@Name), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        UPDATE org.Grade SET
            Code = @Code,
            Name = @Name,
            IsActive = @IsActive,
            ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE GradeId = @GradeId AND RowVer = @RowVer;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Update', N'org.Grade', CONVERT(NVARCHAR(50), @GradeId));
        SELECT GradeId, RowVer FROM org.Grade WHERE GradeId = @GradeId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Shift_Search
    @ActorUserId INT,
    @Search NVARCHAR(100) = NULL,
    @IsActive BIT = NULL,
    @PageNumber INT = 1,
    @PageSize INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Read';
    SET @PageNumber = CASE WHEN @PageNumber > 0 THEN @PageNumber ELSE 1 END;
    SET @PageSize = CASE WHEN @PageSize > 100 THEN 100 WHEN @PageSize > 0 THEN @PageSize ELSE 20 END;
    SELECT ShiftId, Code, Name, StartTime, EndTime, EndsNextDay, WeeklyOffMask, IsActive, RowVer, COUNT(*) OVER () AS TotalCount
    FROM org.Shift
    WHERE (@IsActive IS NULL OR IsActive = @IsActive)
      AND (@Search IS NULL OR Name LIKE @Search + N'%' OR Code LIKE @Search + N'%')
    ORDER BY Name, ShiftId
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Shift_Get
    @ActorUserId INT,
    @ShiftId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Read';
    SELECT ShiftId, Code, Name, StartTime, EndTime, EndsNextDay, WeeklyOffMask, IsActive, RowVer
    FROM org.Shift WHERE ShiftId = @ShiftId;
    IF @@ROWCOUNT = 0 THROW 50404, 'Record not found.', 1;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Shift_Create
    @ActorUserId INT,
    @Code NVARCHAR(20),
    @Name NVARCHAR(100),
    @StartTime TIME(0),
    @EndTime TIME(0),
    @EndsNextDay BIT,
    @WeeklyOffMask TINYINT,
    @IsActive BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
        IF NULLIF(TRIM(@Code), N'') IS NULL
            OR NULLIF(TRIM(@Name), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        INSERT INTO org.Shift (Code, Name, StartTime, EndTime, EndsNextDay, WeeklyOffMask, IsActive, CreatedBy)
        VALUES (@Code, @Name, @StartTime, @EndTime, @EndsNextDay, @WeeklyOffMask, @IsActive, @ActorUserId);
        DECLARE @ShiftId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'org.Shift', CONVERT(NVARCHAR(50), @ShiftId));
        SELECT ShiftId, RowVer FROM org.Shift WHERE ShiftId = @ShiftId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Shift_Update
    @ActorUserId INT,
    @ShiftId INT,
    @RowVer BINARY(8),
    @Code NVARCHAR(20),
    @Name NVARCHAR(100),
    @StartTime TIME(0),
    @EndTime TIME(0),
    @EndsNextDay BIT,
    @WeeklyOffMask TINYINT,
    @IsActive BIT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
        IF NOT EXISTS (SELECT 1 FROM org.Shift WITH (UPDLOCK, HOLDLOCK) WHERE ShiftId = @ShiftId)
            THROW 50404, 'Record not found.', 1;
        IF NULLIF(TRIM(@Code), N'') IS NULL
            OR NULLIF(TRIM(@Name), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        UPDATE org.Shift SET
            Code = @Code,
            Name = @Name,
            StartTime = @StartTime,
            EndTime = @EndTime,
            EndsNextDay = @EndsNextDay,
            WeeklyOffMask = @WeeklyOffMask,
            IsActive = @IsActive,
            ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE ShiftId = @ShiftId AND RowVer = @RowVer;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Update', N'org.Shift', CONVERT(NVARCHAR(50), @ShiftId));
        SELECT ShiftId, RowVer FROM org.Shift WHERE ShiftId = @ShiftId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_HolidayCalendar_Search
    @ActorUserId INT,
    @Search NVARCHAR(100) = NULL,
    @LocationId INT = NULL,
    @IsActive BIT = NULL,
    @PageNumber INT = 1,
    @PageSize INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Holiday.Read';
    SET @PageNumber = CASE WHEN @PageNumber > 0 THEN @PageNumber ELSE 1 END;
    SET @PageSize = CASE WHEN @PageSize > 100 THEN 100 WHEN @PageSize > 0 THEN @PageSize ELSE 20 END;
    SELECT HolidayCalendarId, LocationId, Name, EffectiveFrom, EffectiveTo, IsActive, RowVer, COUNT(*) OVER () AS TotalCount
    FROM org.HolidayCalendar
    WHERE (@IsActive IS NULL OR IsActive = @IsActive)
      AND (@LocationId IS NULL OR LocationId = @LocationId)
      AND (@Search IS NULL OR Name LIKE @Search + N'%')
    ORDER BY Name, HolidayCalendarId
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_HolidayCalendar_Get
    @ActorUserId INT,
    @HolidayCalendarId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Holiday.Read';
    SELECT HolidayCalendarId, LocationId, Name, EffectiveFrom, EffectiveTo, IsActive, RowVer
    FROM org.HolidayCalendar WHERE HolidayCalendarId = @HolidayCalendarId;
    IF @@ROWCOUNT = 0 THROW 50404, 'Record not found.', 1;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_HolidayCalendar_Create
    @ActorUserId INT,
    @LocationId INT,
    @Name NVARCHAR(100),
    @EffectiveFrom DATE,
    @EffectiveTo DATE,
    @IsActive BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Holiday.Manage';
        IF NULLIF(TRIM(@Name), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        IF NOT EXISTS (SELECT 1 FROM org.Location WITH (HOLDLOCK) WHERE LocationId = @LocationId AND IsActive = 1)
            THROW 50409, 'An active Location is required.', 1;
        INSERT INTO org.HolidayCalendar (LocationId, Name, EffectiveFrom, EffectiveTo, IsActive, CreatedBy)
        VALUES (@LocationId, @Name, @EffectiveFrom, @EffectiveTo, @IsActive, @ActorUserId);
        DECLARE @HolidayCalendarId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'org.HolidayCalendar', CONVERT(NVARCHAR(50), @HolidayCalendarId));
        SELECT HolidayCalendarId, RowVer FROM org.HolidayCalendar WHERE HolidayCalendarId = @HolidayCalendarId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_HolidayCalendar_Update
    @ActorUserId INT,
    @HolidayCalendarId INT,
    @RowVer BINARY(8),
    @LocationId INT,
    @Name NVARCHAR(100),
    @EffectiveFrom DATE,
    @EffectiveTo DATE,
    @IsActive BIT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Holiday.Manage';
        IF NOT EXISTS (SELECT 1 FROM org.HolidayCalendar WITH (UPDLOCK, HOLDLOCK) WHERE HolidayCalendarId = @HolidayCalendarId)
            THROW 50404, 'Record not found.', 1;
        IF NULLIF(TRIM(@Name), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        IF NOT EXISTS (SELECT 1 FROM org.Location WITH (HOLDLOCK) WHERE LocationId = @LocationId AND IsActive = 1)
            THROW 50409, 'An active Location is required.', 1;
        IF EXISTS (SELECT 1 FROM org.Holiday WITH (HOLDLOCK)
            WHERE HolidayCalendarId = @HolidayCalendarId AND IsActive = 1
            AND (HolidayDate < @EffectiveFrom OR HolidayDate > @EffectiveTo))
            THROW 50409, 'Active holiday outside new period.', 1;
        UPDATE org.HolidayCalendar SET
            LocationId = @LocationId,
            Name = @Name,
            EffectiveFrom = @EffectiveFrom,
            EffectiveTo = @EffectiveTo,
            IsActive = @IsActive,
            ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE HolidayCalendarId = @HolidayCalendarId AND RowVer = @RowVer;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Update', N'org.HolidayCalendar', CONVERT(NVARCHAR(50), @HolidayCalendarId));
        SELECT HolidayCalendarId, RowVer FROM org.HolidayCalendar WHERE HolidayCalendarId = @HolidayCalendarId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Holiday_Search
    @ActorUserId INT,
    @Search NVARCHAR(100) = NULL,
    @HolidayCalendarId INT = NULL,
    @IsActive BIT = NULL,
    @PageNumber INT = 1,
    @PageSize INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Holiday.Read';
    SET @PageNumber = CASE WHEN @PageNumber > 0 THEN @PageNumber ELSE 1 END;
    SET @PageSize = CASE WHEN @PageSize > 100 THEN 100 WHEN @PageSize > 0 THEN @PageSize ELSE 20 END;
    SELECT HolidayId, HolidayCalendarId, HolidayDate, Name, IsActive, RowVer, COUNT(*) OVER () AS TotalCount
    FROM org.Holiday
    WHERE (@IsActive IS NULL OR IsActive = @IsActive)
      AND (@HolidayCalendarId IS NULL OR HolidayCalendarId = @HolidayCalendarId)
      AND (@Search IS NULL OR Name LIKE @Search + N'%')
    ORDER BY HolidayDate, HolidayId
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Holiday_Get
    @ActorUserId INT,
    @HolidayId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Holiday.Read';
    SELECT HolidayId, HolidayCalendarId, HolidayDate, Name, IsActive, RowVer
    FROM org.Holiday WHERE HolidayId = @HolidayId;
    IF @@ROWCOUNT = 0 THROW 50404, 'Record not found.', 1;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Holiday_Create
    @ActorUserId INT,
    @HolidayCalendarId INT,
    @HolidayDate DATE,
    @Name NVARCHAR(100),
    @IsActive BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Holiday.Manage';
        IF NULLIF(TRIM(@Name), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        IF NOT EXISTS (SELECT 1 FROM org.HolidayCalendar WITH (HOLDLOCK)
            WHERE HolidayCalendarId = @HolidayCalendarId AND IsActive = 1
              AND @HolidayDate >= EffectiveFrom AND (EffectiveTo IS NULL OR @HolidayDate <= EffectiveTo))
            THROW 50409, 'An active calendar covering this date is required.', 1;
        INSERT INTO org.Holiday (HolidayCalendarId, HolidayDate, Name, IsActive, CreatedBy)
        VALUES (@HolidayCalendarId, @HolidayDate, @Name, @IsActive, @ActorUserId);
        DECLARE @HolidayId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'org.Holiday', CONVERT(NVARCHAR(50), @HolidayId));
        SELECT HolidayId, RowVer FROM org.Holiday WHERE HolidayId = @HolidayId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Holiday_Update
    @ActorUserId INT,
    @HolidayId INT,
    @RowVer BINARY(8),
    @HolidayCalendarId INT,
    @HolidayDate DATE,
    @Name NVARCHAR(100),
    @IsActive BIT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Holiday.Manage';
        IF NOT EXISTS (SELECT 1 FROM org.Holiday WITH (UPDLOCK, HOLDLOCK) WHERE HolidayId = @HolidayId)
            THROW 50404, 'Record not found.', 1;
        IF NULLIF(TRIM(@Name), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        IF NOT EXISTS (SELECT 1 FROM org.HolidayCalendar WITH (HOLDLOCK)
            WHERE HolidayCalendarId = @HolidayCalendarId AND IsActive = 1
              AND @HolidayDate >= EffectiveFrom AND (EffectiveTo IS NULL OR @HolidayDate <= EffectiveTo))
            THROW 50409, 'An active calendar covering this date is required.', 1;
        UPDATE org.Holiday SET
            HolidayCalendarId = @HolidayCalendarId,
            HolidayDate = @HolidayDate,
            Name = @Name,
            IsActive = @IsActive,
            ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE HolidayId = @HolidayId AND RowVer = @RowVer;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Update', N'org.Holiday', CONVERT(NVARCHAR(50), @HolidayId));
        SELECT HolidayId, RowVer FROM org.Holiday WHERE HolidayId = @HolidayId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_ShiftAssignment_Search
    @ActorUserId INT,
    @EmployeeId INT = NULL,
    @IsActive BIT = NULL,
    @PageNumber INT = 1,
    @PageSize INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
    SET @PageNumber = CASE WHEN @PageNumber > 0 THEN @PageNumber ELSE 1 END;
    SET @PageSize = CASE WHEN @PageSize > 100 THEN 100 WHEN @PageSize > 0 THEN @PageSize ELSE 20 END;
    SELECT ShiftAssignmentId, EmployeeId, ShiftId, EffectiveFrom, EffectiveTo, IsActive, RowVer, COUNT(*) OVER () AS TotalCount
    FROM org.ShiftAssignment
    WHERE (@IsActive IS NULL OR IsActive = @IsActive)
      AND (@EmployeeId IS NULL OR EmployeeId = @EmployeeId)
    ORDER BY EffectiveFrom DESC, ShiftAssignmentId
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_ShiftAssignment_Get
    @ActorUserId INT,
    @ShiftAssignmentId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
    SELECT ShiftAssignmentId, EmployeeId, ShiftId, EffectiveFrom, EffectiveTo, IsActive, RowVer
    FROM org.ShiftAssignment WHERE ShiftAssignmentId = @ShiftAssignmentId;
    IF @@ROWCOUNT = 0 THROW 50404, 'Record not found.', 1;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_ShiftAssignment_Create
    @ActorUserId INT,
    @EmployeeId INT,
    @ShiftId INT,
    @EffectiveFrom DATE,
    @EffectiveTo DATE,
    @IsActive BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage', @EmployeeId;
        IF NOT EXISTS (SELECT 1 FROM org.Shift WITH (HOLDLOCK) WHERE ShiftId = @ShiftId AND IsActive = 1)
            THROW 50409, 'An active Shift is required.', 1;
        INSERT INTO org.ShiftAssignment (EmployeeId, ShiftId, EffectiveFrom, EffectiveTo, IsActive, CreatedBy)
        VALUES (@EmployeeId, @ShiftId, @EffectiveFrom, @EffectiveTo, @IsActive, @ActorUserId);
        DECLARE @ShiftAssignmentId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'org.ShiftAssignment', CONVERT(NVARCHAR(50), @ShiftAssignmentId));
        SELECT ShiftAssignmentId, RowVer FROM org.ShiftAssignment WHERE ShiftAssignmentId = @ShiftAssignmentId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_ShiftAssignment_Update
    @ActorUserId INT,
    @ShiftAssignmentId INT,
    @RowVer BINARY(8),
    @EmployeeId INT,
    @ShiftId INT,
    @EffectiveFrom DATE,
    @EffectiveTo DATE,
    @IsActive BIT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
        IF NOT EXISTS (SELECT 1 FROM org.ShiftAssignment WITH (UPDLOCK, HOLDLOCK) WHERE ShiftAssignmentId = @ShiftAssignmentId)
            THROW 50404, 'Record not found.', 1;
        EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage', @EmployeeId;
        IF NOT EXISTS (SELECT 1 FROM org.Shift WITH (HOLDLOCK) WHERE ShiftId = @ShiftId AND IsActive = 1)
            THROW 50409, 'An active Shift is required.', 1;
        IF NOT EXISTS (SELECT 1 FROM org.ShiftAssignment WHERE ShiftAssignmentId = @ShiftAssignmentId AND EmployeeId = @EmployeeId)
            THROW 50409, 'Cannot reassign an existing record to another employee.', 1;
        UPDATE org.ShiftAssignment SET
            EmployeeId = @EmployeeId,
            ShiftId = @ShiftId,
            EffectiveFrom = @EffectiveFrom,
            EffectiveTo = @EffectiveTo,
            IsActive = @IsActive,
            ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE ShiftAssignmentId = @ShiftAssignmentId AND RowVer = @RowVer;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Update', N'org.ShiftAssignment', CONVERT(NVARCHAR(50), @ShiftAssignmentId));
        SELECT ShiftAssignmentId, RowVer FROM org.ShiftAssignment WHERE ShiftAssignmentId = @ShiftAssignmentId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
