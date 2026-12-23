SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
-- Public directory projections never include date of birth, identifiers or bank data.
CREATE OR ALTER PROCEDURE hr.usp_Employee_Search
    @ActorUserId INT,
    @Search NVARCHAR(100) = NULL,
    @PageNumber INT = 1,
    @PageSize INT = 20,
    @LocationId INT = NULL,
    @DepartmentId INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Directory', @List = 1;
    SET @PageNumber = CASE WHEN @PageNumber > 0 THEN @PageNumber ELSE 1 END;
    SET @PageSize = CASE WHEN @PageSize > 100 THEN 100 WHEN @PageSize > 0 THEN @PageSize ELSE 20 END;
    SELECT e.EmployeeId, e.EmployeeCode, e.FirstName, e.LastName, e.WorkEmail,
           e.DateOfJoining, e.DateOfExit, e.EmploymentType, e.LocationId, e.DepartmentId,
           d.Name AS DepartmentName, e.DesignationId, e.ManagerId, e.GradeId, e.RowVer, COUNT(*) OVER () AS TotalCount
    FROM hr.Employee AS e
    JOIN org.Department AS d ON d.DepartmentId = e.DepartmentId
    JOIN hr.ufn_EmployeeScope(@ActorUserId, N'Directory') AS s ON s.EmployeeId = e.EmployeeId
    WHERE (@LocationId IS NULL OR e.LocationId = @LocationId)
      AND (@DepartmentId IS NULL OR e.DepartmentId = @DepartmentId)
      AND (@Search IS NULL OR e.EmployeeCode LIKE @Search + N'%'
           OR e.FirstName LIKE @Search + N'%' OR e.LastName LIKE @Search + N'%')
    ORDER BY e.EmployeeCode
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_Employee_Get
    @ActorUserId INT,
    @EmployeeId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Directory', @EmployeeId;
    SELECT e.EmployeeId, e.EmployeeCode, e.FirstName, e.LastName, e.WorkEmail,
           e.DateOfJoining, e.DateOfExit, e.EmploymentType, e.LocationId, e.DepartmentId,
           d.Name AS DepartmentName, e.DesignationId, e.ManagerId, e.GradeId, e.RowVer
    FROM hr.Employee AS e
    JOIN org.Department AS d ON d.DepartmentId = e.DepartmentId
    JOIN hr.ufn_EmployeeScope(@ActorUserId, N'Directory') AS s ON s.EmployeeId = e.EmployeeId
    WHERE e.EmployeeId = @EmployeeId;
    IF @@ROWCOUNT = 0 THROW 50404, 'Employee not found.', 1;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_Employee_Create
    @ActorUserId INT,
    @EmployeeCode NVARCHAR(20),
    @FirstName NVARCHAR(100),
    @LastName NVARCHAR(100),
    @WorkEmail NVARCHAR(256),
    @Gender CHAR(1),
    @DateOfBirth DATE,
    @DateOfJoining DATE,
    @EmploymentType VARCHAR(20),
    @LocationId INT,
    @DepartmentId INT,
    @DesignationId INT,
    @ManagerId INT = NULL,
    @GradeId INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Employee.Write';
        IF @DateOfBirth IS NULL OR @DateOfJoining IS NULL OR @DateOfBirth >= @DateOfJoining
            THROW 50409, 'Invalid employee dates.', 1;
        -- Serialise changes to reporting lines, including concurrent reciprocal moves.
        DECLARE @LockResult INT;
        EXEC @LockResult = sys.sp_getapplock @Resource = N'HRMS.ReportingLines',
            @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 10000;
        IF @LockResult < 0 THROW 50409, 'Reporting lines are busy.', 1;
        IF NULLIF(TRIM(@EmployeeCode), N'') IS NULL
            OR NULLIF(TRIM(@FirstName), N'') IS NULL
            OR NULLIF(TRIM(@LastName), N'') IS NULL
            OR NULLIF(TRIM(@WorkEmail), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        IF NOT EXISTS (SELECT 1 FROM org.Location WITH (HOLDLOCK) WHERE LocationId = @LocationId AND IsActive = 1)
            THROW 50409, 'An active Location is required.', 1;
        IF NOT EXISTS (SELECT 1 FROM org.Department WITH (HOLDLOCK) WHERE DepartmentId = @DepartmentId AND IsActive = 1)
            THROW 50409, 'An active Department is required.', 1;
        IF NOT EXISTS (SELECT 1 FROM org.Designation WITH (HOLDLOCK) WHERE DesignationId = @DesignationId AND IsActive = 1)
            THROW 50409, 'An active Designation is required.', 1;
        IF @GradeId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM org.Grade WITH (HOLDLOCK) WHERE GradeId = @GradeId AND IsActive = 1)
            THROW 50409, 'An active Grade is required.', 1;
        IF @ManagerId IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM hr.Employee WITH (HOLDLOCK)
            WHERE EmployeeId = @ManagerId AND IsDeleted = 0 AND DateOfExit IS NULL
        ) THROW 50409, 'Active manager required.', 1;
        INSERT INTO hr.Employee (EmployeeCode, FirstName, LastName, WorkEmail, Gender, DateOfBirth, DateOfJoining, EmploymentType, LocationId, DepartmentId, DesignationId, ManagerId, GradeId, CreatedBy)
        VALUES (@EmployeeCode, @FirstName, @LastName, @WorkEmail, @Gender, @DateOfBirth, @DateOfJoining, @EmploymentType, @LocationId, @DepartmentId, @DesignationId, @ManagerId, @GradeId, @ActorUserId);
        DECLARE @EmployeeId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO hr.EmploymentHistory (EmployeeId, LocationId, DepartmentId, DesignationId, GradeId, ManagerId, EmploymentType, EffectiveFrom, CreatedBy)
        VALUES (@EmployeeId, @LocationId, @DepartmentId, @DesignationId, @GradeId, @ManagerId, @EmploymentType, @DateOfJoining, @ActorUserId);
        DECLARE @EmploymentHistoryId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'hr.EmploymentHistory', CONVERT(NVARCHAR(50), @EmploymentHistoryId));
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'hr.Employee', CONVERT(NVARCHAR(50), @EmployeeId));
        SELECT EmployeeId, RowVer FROM hr.Employee WHERE EmployeeId = @EmployeeId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_Employee_Update
    @ActorUserId INT,
    @EmployeeId INT,
    @RowVer BINARY(8),
    @EmployeeCode NVARCHAR(20),
    @FirstName NVARCHAR(100),
    @LastName NVARCHAR(100),
    @WorkEmail NVARCHAR(256),
    @EmploymentType VARCHAR(20),
    @LocationId INT,
    @DepartmentId INT,
    @DesignationId INT,
    @ManagerId INT = NULL,
    @GradeId INT = NULL,
    @EffectiveFrom DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Employee.Write', @EmployeeId;
        -- Serialise changes to reporting lines, including concurrent reciprocal moves.
        DECLARE @LockResult INT;
        EXEC @LockResult = sys.sp_getapplock @Resource = N'HRMS.ReportingLines',
            @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 10000;
        IF @LockResult < 0 THROW 50409, 'Reporting lines are busy.', 1;
        IF NOT EXISTS (SELECT 1 FROM hr.Employee WITH (UPDLOCK, HOLDLOCK) WHERE EmployeeId = @EmployeeId AND IsDeleted = 0)
            THROW 50404, 'Record not found.', 1;
        DECLARE @CursorId INT = @ManagerId;
        DECLARE @Visited TABLE (EmployeeId INT PRIMARY KEY);
        WHILE @CursorId IS NOT NULL
        BEGIN
            IF @CursorId = @EmployeeId OR EXISTS (SELECT 1 FROM @Visited WHERE EmployeeId = @CursorId)
                THROW 50409, 'Circular reporting relationship.', 1;
            INSERT INTO @Visited (EmployeeId) VALUES (@CursorId);
            SET @CursorId = (SELECT ManagerId FROM hr.Employee WITH (HOLDLOCK) WHERE EmployeeId = @CursorId);
        END;
        IF NULLIF(TRIM(@EmployeeCode), N'') IS NULL
            OR NULLIF(TRIM(@FirstName), N'') IS NULL
            OR NULLIF(TRIM(@LastName), N'') IS NULL
            OR NULLIF(TRIM(@WorkEmail), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        IF NOT EXISTS (SELECT 1 FROM org.Location WITH (HOLDLOCK) WHERE LocationId = @LocationId AND IsActive = 1)
            THROW 50409, 'An active Location is required.', 1;
        IF NOT EXISTS (SELECT 1 FROM org.Department WITH (HOLDLOCK) WHERE DepartmentId = @DepartmentId AND IsActive = 1)
            THROW 50409, 'An active Department is required.', 1;
        IF NOT EXISTS (SELECT 1 FROM org.Designation WITH (HOLDLOCK) WHERE DesignationId = @DesignationId AND IsActive = 1)
            THROW 50409, 'An active Designation is required.', 1;
        IF @GradeId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM org.Grade WITH (HOLDLOCK) WHERE GradeId = @GradeId AND IsActive = 1)
            THROW 50409, 'An active Grade is required.', 1;
        IF @ManagerId IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM hr.Employee WITH (HOLDLOCK)
            WHERE EmployeeId = @ManagerId AND IsDeleted = 0 AND DateOfExit IS NULL
        ) THROW 50409, 'Active manager required.', 1;
        IF EXISTS (
            SELECT LocationId, DepartmentId, DesignationId, GradeId, ManagerId, EmploymentType
            FROM hr.Employee WHERE EmployeeId = @EmployeeId
            EXCEPT SELECT @LocationId, @DepartmentId, @DesignationId, @GradeId, @ManagerId, @EmploymentType
        )
        BEGIN
            IF @EffectiveFrom IS NULL OR @EffectiveFrom < (SELECT DateOfJoining FROM hr.Employee WHERE EmployeeId = @EmployeeId)
                OR EXISTS (SELECT 1 FROM hr.EmploymentHistory
                           WHERE EmployeeId = @EmployeeId AND EffectiveFrom > @EffectiveFrom)
                OR @EffectiveFrom > CONVERT(DATE, SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'India Standard Time')
                THROW 50409, 'A valid current assignment date is required.', 1;
            INSERT INTO hr.EmploymentHistory (EmployeeId, LocationId, DepartmentId, DesignationId, GradeId, ManagerId, EmploymentType, EffectiveFrom, CreatedBy)
            VALUES (@EmployeeId, @LocationId, @DepartmentId, @DesignationId, @GradeId, @ManagerId, @EmploymentType, @EffectiveFrom, @ActorUserId);
            DECLARE @EmploymentHistoryId INT = CONVERT(INT, SCOPE_IDENTITY());
            INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
            VALUES (@ActorUserId, N'Create', N'hr.EmploymentHistory', CONVERT(NVARCHAR(50), @EmploymentHistoryId));
        END;
        UPDATE hr.Employee SET
            EmployeeCode = @EmployeeCode,
            FirstName = @FirstName,
            LastName = @LastName,
            WorkEmail = @WorkEmail,
            EmploymentType = @EmploymentType,
            LocationId = @LocationId,
            DepartmentId = @DepartmentId,
            DesignationId = @DesignationId,
            ManagerId = @ManagerId,
            GradeId = @GradeId,
            ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE EmployeeId = @EmployeeId AND RowVer = @RowVer AND IsDeleted = 0;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Update', N'hr.Employee', CONVERT(NVARCHAR(50), @EmployeeId));
        SELECT EmployeeId, RowVer FROM hr.Employee WHERE EmployeeId = @EmployeeId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_Employee_Delete
    @ActorUserId INT,
    @EmployeeId INT,
    @RowVer BINARY(8)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Employee.Write', @EmployeeId;
        -- Serialise changes to reporting lines, including concurrent reciprocal moves.
        DECLARE @LockResult INT;
        EXEC @LockResult = sys.sp_getapplock @Resource = N'HRMS.ReportingLines',
            @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 10000;
        IF @LockResult < 0 THROW 50409, 'Reporting lines are busy.', 1;
        IF NOT EXISTS (SELECT 1 FROM hr.Employee WITH (UPDLOCK, HOLDLOCK) WHERE EmployeeId = @EmployeeId AND IsDeleted = 0)
            THROW 50404, 'Record not found.', 1;
        IF EXISTS (SELECT 1 FROM hr.Employee WHERE ManagerId = @EmployeeId AND IsDeleted = 0)
            THROW 50409, 'Reassign direct reports before retiring a manager.', 1;
        IF EXISTS (SELECT 1 FROM auth.AppUser WITH (HOLDLOCK) WHERE EmployeeId = @EmployeeId AND IsActive = 1)
            THROW 50409, 'Deactivate the linked account before retiring an employee.', 1;
        UPDATE hr.Employee SET IsDeleted = 1, ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE EmployeeId = @EmployeeId AND RowVer = @RowVer AND IsDeleted = 0;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Delete', N'hr.Employee', CONVERT(NVARCHAR(50), @EmployeeId));
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_EmploymentHistory_Search
    @ActorUserId INT,
    @EmployeeId INT,
    @PageNumber INT = 1,
    @PageSize INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'History.Read', @EmployeeId;
    SET @PageNumber = CASE WHEN @PageNumber > 0 THEN @PageNumber ELSE 1 END;
    SET @PageSize = CASE WHEN @PageSize > 100 THEN 100 WHEN @PageSize > 0 THEN @PageSize ELSE 20 END;
    SELECT EmploymentHistoryId, EmployeeId, LocationId, DepartmentId, DesignationId, GradeId, ManagerId, EmploymentType,
           EffectiveFrom, RowVer, COUNT(*) OVER () AS TotalCount
    FROM hr.EmploymentHistory WHERE EmployeeId = @EmployeeId AND EXISTS (
        SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId, N'History.Read') WHERE EmployeeId = @EmployeeId)
    ORDER BY EffectiveFrom DESC, EmploymentHistoryId DESC
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_EmploymentHistory_Create
    @ActorUserId INT,
    @EmployeeId INT,
    @EffectiveFrom DATE,
    @EmploymentType VARCHAR(20),
    @LocationId INT,
    @DepartmentId INT,
    @DesignationId INT,
    @ManagerId INT = NULL,
    @GradeId INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Employee.Write', @EmployeeId;
        -- Serialise changes to reporting lines, including concurrent reciprocal moves.
        DECLARE @LockResult INT;
        EXEC @LockResult = sys.sp_getapplock @Resource = N'HRMS.ReportingLines',
            @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 10000;
        IF @LockResult < 0 THROW 50409, 'Reporting lines are busy.', 1;
        IF NOT EXISTS (SELECT 1 FROM hr.Employee WITH (UPDLOCK, HOLDLOCK) WHERE EmployeeId = @EmployeeId AND IsDeleted = 0)
            THROW 50404, 'Record not found.', 1;
        IF @EffectiveFrom IS NULL OR @EffectiveFrom < (SELECT DateOfJoining FROM hr.Employee WHERE EmployeeId = @EmployeeId)
            OR NOT EXISTS (SELECT 1 FROM hr.EmploymentHistory WHERE EmployeeId = @EmployeeId AND EffectiveFrom > @EffectiveFrom)
            THROW 50409, 'Use employee update for the current assignment.', 1;
        IF @EmploymentType NOT IN ('Permanent','FixedTerm','Intern','Contract')
            THROW 50409, 'Unknown employment type.', 1;
        INSERT INTO hr.EmploymentHistory (EmployeeId, LocationId, DepartmentId, DesignationId, GradeId, ManagerId, EmploymentType, EffectiveFrom, CreatedBy)
        VALUES (@EmployeeId, @LocationId, @DepartmentId, @DesignationId, @GradeId, @ManagerId, @EmploymentType, @EffectiveFrom, @ActorUserId);
        DECLARE @EmploymentHistoryId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'hr.EmploymentHistory', CONVERT(NVARCHAR(50), @EmploymentHistoryId));
        SELECT EmploymentHistoryId, RowVer FROM hr.EmploymentHistory WHERE EmploymentHistoryId = @EmploymentHistoryId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_EmployeeIdentity_Get
    @ActorUserId INT,
    @EmployeeId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Identity.Read', @EmployeeId;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Read', N'hr.EmployeeIdentity', CONVERT(NVARCHAR(50), @EmployeeId));
        SELECT EmployeeId, Gender, DateOfBirth, RowVer FROM hr.Employee
        WHERE EmployeeId = @EmployeeId AND IsDeleted = 0;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_EmployeeIdentity_Update
    @ActorUserId INT,
    @EmployeeId INT,
    @RowVer BINARY(8),
    @Gender CHAR(1),
    @DateOfBirth DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Identity.Manage', @EmployeeId;
        UPDATE hr.Employee SET
            Gender = @Gender,
            DateOfBirth = @DateOfBirth,
            ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE EmployeeId = @EmployeeId AND RowVer = @RowVer AND IsDeleted = 0;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Update', N'hr.EmployeeIdentity', CONVERT(NVARCHAR(50), @EmployeeId));
        SELECT EmployeeId, RowVer FROM hr.Employee WHERE EmployeeId = @EmployeeId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

-- Protected data uses dated versions. The caller encrypts values before passing
-- them here. Only scoped, audited single-record reads return binary envelopes.
CREATE OR ALTER PROCEDURE hr.usp_EmployeeBank_Get
    @ActorUserId INT,
    @EmployeeId INT,
    @AsOf DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Identity.Read', @EmployeeId;
        DECLARE @EmployeeBankId INT;
        SELECT @EmployeeBankId = EmployeeBankId FROM hr.EmployeeBank WITH (HOLDLOCK)
        WHERE EmployeeId = @EmployeeId AND EffectiveFrom <= @AsOf AND (EffectiveTo IS NULL OR EffectiveTo >= @AsOf);
        IF @@ROWCOUNT = 0 THROW 50404, 'No record on this date.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Read', N'hr.EmployeeBank', CONVERT(NVARCHAR(50), @EmployeeBankId));
        SELECT EmployeeBankId, EmployeeId, AccountCiphertext, BankName, Ifsc, KeyVersion, EffectiveFrom, EffectiveTo, RowVer
        FROM hr.EmployeeBank WHERE EmployeeBankId = @EmployeeBankId AND EmployeeId = @EmployeeId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_EmployeeBank_Create
    @ActorUserId INT,
    @EmployeeId INT,
    @AccountCiphertext VARBINARY(1024),
    @BankName NVARCHAR(150),
    @Ifsc NVARCHAR(20),
    @KeyVersion NVARCHAR(200),
    @EffectiveFrom DATE,
    @EffectiveTo DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Identity.Manage', @EmployeeId;
        IF NULLIF(TRIM(@BankName), N'') IS NULL
            OR NULLIF(TRIM(@Ifsc), N'') IS NULL
            OR NULLIF(TRIM(@KeyVersion), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        IF EXISTS (
            SELECT 1 FROM hr.EmployeeBank WITH (UPDLOCK, HOLDLOCK)
            WHERE EmployeeId = @EmployeeId
              AND (@EffectiveTo IS NULL OR EffectiveFrom <= @EffectiveTo)
              AND (EffectiveTo IS NULL OR EffectiveTo >= @EffectiveFrom)
        ) THROW 50409, 'Overlapping effective dates.', 1;
        INSERT INTO hr.EmployeeBank (EmployeeId, AccountCiphertext, BankName, Ifsc, KeyVersion, EffectiveFrom, EffectiveTo, CreatedBy)
        VALUES (@EmployeeId, @AccountCiphertext, @BankName, @Ifsc, @KeyVersion, @EffectiveFrom, @EffectiveTo, @ActorUserId);
        DECLARE @EmployeeBankId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'hr.EmployeeBank', CONVERT(NVARCHAR(50), @EmployeeBankId));
        SELECT EmployeeBankId, RowVer FROM hr.EmployeeBank WHERE EmployeeBankId = @EmployeeBankId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_EmployeeBank_Update
    @ActorUserId INT,
    @EmployeeId INT,
    @EmployeeBankId INT,
    @RowVer BINARY(8),
    @AccountCiphertext VARBINARY(1024),
    @BankName NVARCHAR(150),
    @Ifsc NVARCHAR(20),
    @KeyVersion NVARCHAR(200),
    @EffectiveFrom DATE,
    @EffectiveTo DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Identity.Manage', @EmployeeId;
        IF NULLIF(TRIM(@BankName), N'') IS NULL
            OR NULLIF(TRIM(@Ifsc), N'') IS NULL
            OR NULLIF(TRIM(@KeyVersion), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        IF NOT EXISTS (SELECT 1 FROM hr.EmployeeBank WITH (UPDLOCK, HOLDLOCK) WHERE EmployeeBankId = @EmployeeBankId AND EmployeeId = @EmployeeId)
            THROW 50404, 'Record not found.', 1;
        IF EXISTS (
            SELECT 1 FROM hr.EmployeeBank WITH (UPDLOCK, HOLDLOCK)
            WHERE EmployeeId = @EmployeeId AND EmployeeBankId <> @EmployeeBankId
              AND (@EffectiveTo IS NULL OR EffectiveFrom <= @EffectiveTo)
              AND (EffectiveTo IS NULL OR EffectiveTo >= @EffectiveFrom)
        ) THROW 50409, 'Overlapping effective dates.', 1;
        UPDATE hr.EmployeeBank SET
            AccountCiphertext = @AccountCiphertext,
            BankName = @BankName,
            Ifsc = @Ifsc,
            KeyVersion = @KeyVersion,
            EffectiveFrom = @EffectiveFrom,
            EffectiveTo = @EffectiveTo,
            ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE EmployeeBankId = @EmployeeBankId AND RowVer = @RowVer AND EmployeeId = @EmployeeId;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Update', N'hr.EmployeeBank', CONVERT(NVARCHAR(50), @EmployeeBankId));
        SELECT EmployeeBankId, RowVer FROM hr.EmployeeBank WHERE EmployeeBankId = @EmployeeBankId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_EmployeeStatutory_Get
    @ActorUserId INT,
    @EmployeeId INT,
    @AsOf DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Identity.Read', @EmployeeId;
        DECLARE @EmployeeStatutoryId INT;
        SELECT @EmployeeStatutoryId = EmployeeStatutoryId FROM hr.EmployeeStatutory WITH (HOLDLOCK)
        WHERE EmployeeId = @EmployeeId AND EffectiveFrom <= @AsOf AND (EffectiveTo IS NULL OR EffectiveTo >= @AsOf);
        IF @@ROWCOUNT = 0 THROW 50404, 'No record on this date.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Read', N'hr.EmployeeStatutory', CONVERT(NVARCHAR(50), @EmployeeStatutoryId));
        SELECT EmployeeStatutoryId, EmployeeId, PanCiphertext, AadhaarLast4, UanCiphertext, EsiCiphertext, KeyVersion, EffectiveFrom, EffectiveTo, RowVer
        FROM hr.EmployeeStatutory WHERE EmployeeStatutoryId = @EmployeeStatutoryId AND EmployeeId = @EmployeeId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_EmployeeStatutory_Create
    @ActorUserId INT,
    @EmployeeId INT,
    @PanCiphertext VARBINARY(1024),
    @AadhaarLast4 VARCHAR(32),
    @UanCiphertext VARBINARY(1024),
    @EsiCiphertext VARBINARY(1024),
    @KeyVersion NVARCHAR(200),
    @EffectiveFrom DATE,
    @EffectiveTo DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Identity.Manage', @EmployeeId;
        IF NULLIF(TRIM(@KeyVersion), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        IF @AadhaarLast4 IS NOT NULL AND (DATALENGTH(@AadhaarLast4) <> 4
            OR @AadhaarLast4 COLLATE Latin1_General_100_BIN2 LIKE '%[^0-9]%')
            THROW 50409, 'Only the last four Aadhaar digits may be supplied.', 1;
        IF EXISTS (
            SELECT 1 FROM hr.EmployeeStatutory WITH (UPDLOCK, HOLDLOCK)
            WHERE EmployeeId = @EmployeeId
              AND (@EffectiveTo IS NULL OR EffectiveFrom <= @EffectiveTo)
              AND (EffectiveTo IS NULL OR EffectiveTo >= @EffectiveFrom)
        ) THROW 50409, 'Overlapping effective dates.', 1;
        INSERT INTO hr.EmployeeStatutory (EmployeeId, PanCiphertext, AadhaarLast4, UanCiphertext, EsiCiphertext, KeyVersion, EffectiveFrom, EffectiveTo, CreatedBy)
        VALUES (@EmployeeId, @PanCiphertext, @AadhaarLast4, @UanCiphertext, @EsiCiphertext, @KeyVersion, @EffectiveFrom, @EffectiveTo, @ActorUserId);
        DECLARE @EmployeeStatutoryId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'hr.EmployeeStatutory', CONVERT(NVARCHAR(50), @EmployeeStatutoryId));
        SELECT EmployeeStatutoryId, RowVer FROM hr.EmployeeStatutory WHERE EmployeeStatutoryId = @EmployeeStatutoryId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_EmployeeStatutory_Update
    @ActorUserId INT,
    @EmployeeId INT,
    @EmployeeStatutoryId INT,
    @RowVer BINARY(8),
    @PanCiphertext VARBINARY(1024),
    @AadhaarLast4 VARCHAR(32),
    @UanCiphertext VARBINARY(1024),
    @EsiCiphertext VARBINARY(1024),
    @KeyVersion NVARCHAR(200),
    @EffectiveFrom DATE,
    @EffectiveTo DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Identity.Manage', @EmployeeId;
        IF NULLIF(TRIM(@KeyVersion), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        IF @AadhaarLast4 IS NOT NULL AND (DATALENGTH(@AadhaarLast4) <> 4
            OR @AadhaarLast4 COLLATE Latin1_General_100_BIN2 LIKE '%[^0-9]%')
            THROW 50409, 'Only the last four Aadhaar digits may be supplied.', 1;
        IF NOT EXISTS (SELECT 1 FROM hr.EmployeeStatutory WITH (UPDLOCK, HOLDLOCK) WHERE EmployeeStatutoryId = @EmployeeStatutoryId AND EmployeeId = @EmployeeId)
            THROW 50404, 'Record not found.', 1;
        IF EXISTS (
            SELECT 1 FROM hr.EmployeeStatutory WITH (UPDLOCK, HOLDLOCK)
            WHERE EmployeeId = @EmployeeId AND EmployeeStatutoryId <> @EmployeeStatutoryId
              AND (@EffectiveTo IS NULL OR EffectiveFrom <= @EffectiveTo)
              AND (EffectiveTo IS NULL OR EffectiveTo >= @EffectiveFrom)
        ) THROW 50409, 'Overlapping effective dates.', 1;
        UPDATE hr.EmployeeStatutory SET
            PanCiphertext = @PanCiphertext,
            AadhaarLast4 = @AadhaarLast4,
            UanCiphertext = @UanCiphertext,
            EsiCiphertext = @EsiCiphertext,
            KeyVersion = @KeyVersion,
            EffectiveFrom = @EffectiveFrom,
            EffectiveTo = @EffectiveTo,
            ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE EmployeeStatutoryId = @EmployeeStatutoryId AND RowVer = @RowVer AND EmployeeId = @EmployeeId;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Update', N'hr.EmployeeStatutory', CONVERT(NVARCHAR(50), @EmployeeStatutoryId));
        SELECT EmployeeStatutoryId, RowVer FROM hr.EmployeeStatutory WHERE EmployeeStatutoryId = @EmployeeStatutoryId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

-- Only opaque private file keys. Register after scanning and redaction.
-- Identity documents require both document and identity access.
CREATE OR ALTER PROCEDURE hr.usp_EmployeeDocument_Search
    @ActorUserId INT,
    @EmployeeId INT,
    @PageNumber INT = 1,
    @PageSize INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Document.Read', @EmployeeId;
        SET @PageNumber = CASE WHEN @PageNumber > 0 THEN @PageNumber ELSE 1 END;
        SET @PageSize = CASE WHEN @PageSize > 100 THEN 100 WHEN @PageSize > 0 THEN @PageSize ELSE 20 END;
        SELECT d.EmployeeDocumentId, d.EmployeeId, d.DocumentType, d.IsIdentity, d.ReleasedToEmployee,
               d.CreatedAtUtc, d.RowVer, COUNT(*) OVER () AS TotalCount
        INTO #Documents FROM hr.EmployeeDocument AS d
        WHERE d.EmployeeId = @EmployeeId AND d.IsDeleted = 0
          AND (d.ReleasedToEmployee = 1 OR EXISTS (
              SELECT 1 FROM auth.ufn_Grants(@ActorUserId) WHERE Code = N'Document.Read' AND DataScope = 'All'))
          AND (d.IsIdentity = 0 OR EXISTS (
              SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId, N'Identity.Read') WHERE EmployeeId = d.EmployeeId))
        ORDER BY d.EmployeeDocumentId DESC
        OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        SELECT @ActorUserId, N'Read', N'hr.EmployeeDocument', CONVERT(NVARCHAR(50), EmployeeDocumentId)
        FROM #Documents;
        SELECT EmployeeDocumentId, EmployeeId, DocumentType, IsIdentity, ReleasedToEmployee,
               CreatedAtUtc, RowVer, TotalCount FROM #Documents ORDER BY EmployeeDocumentId DESC;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_EmployeeDocument_Get
    @ActorUserId INT,
    @EmployeeId INT,
    @EmployeeDocumentId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Document.Read', @EmployeeId;
        SELECT d.EmployeeDocumentId, d.EmployeeId, d.DocumentType, d.StorageKey, d.IsIdentity,
               d.ReleasedToEmployee, d.RowVer
        INTO #Document FROM hr.EmployeeDocument AS d
        WHERE d.EmployeeDocumentId = @EmployeeDocumentId AND d.EmployeeId = @EmployeeId AND d.IsDeleted = 0
          AND (d.ReleasedToEmployee = 1 OR EXISTS (
              SELECT 1 FROM auth.ufn_Grants(@ActorUserId) WHERE Code = N'Document.Read' AND DataScope = 'All'))
          AND (d.IsIdentity = 0 OR EXISTS (
              SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId, N'Identity.Read') WHERE EmployeeId = d.EmployeeId));
        IF @@ROWCOUNT = 0 THROW 50404, 'Document not found.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Read', N'hr.EmployeeDocument', CONVERT(NVARCHAR(50), @EmployeeDocumentId));
        SELECT EmployeeDocumentId, EmployeeId, DocumentType, StorageKey, IsIdentity, ReleasedToEmployee, RowVer
        FROM #Document;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_EmployeeDocument_Create
    @ActorUserId INT,
    @EmployeeId INT,
    @DocumentType NVARCHAR(80),
    @StorageKey UNIQUEIDENTIFIER,
    @IsIdentity BIT,
    @ReleasedToEmployee BIT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Document.Manage', @EmployeeId;
        IF @IsIdentity = 1 EXEC auth.usp_Access_Require @ActorUserId, N'Identity.Manage', @EmployeeId;
        IF NULLIF(TRIM(@DocumentType), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        INSERT INTO hr.EmployeeDocument (EmployeeId, DocumentType, StorageKey, IsIdentity, ReleasedToEmployee, CreatedBy)
        VALUES (@EmployeeId, @DocumentType, @StorageKey, @IsIdentity, @ReleasedToEmployee, @ActorUserId);
        DECLARE @EmployeeDocumentId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'hr.EmployeeDocument', CONVERT(NVARCHAR(50), @EmployeeDocumentId));
        SELECT EmployeeDocumentId, RowVer FROM hr.EmployeeDocument WHERE EmployeeDocumentId = @EmployeeDocumentId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_EmployeeDocument_Delete
    @ActorUserId INT,
    @EmployeeId INT,
    @EmployeeDocumentId INT,
    @RowVer BINARY(8)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Document.Manage', @EmployeeId;
        IF NOT EXISTS (SELECT 1 FROM hr.EmployeeDocument WITH (UPDLOCK, HOLDLOCK) WHERE EmployeeDocumentId = @EmployeeDocumentId AND EmployeeId = @EmployeeId AND IsDeleted = 0)
            THROW 50404, 'Record not found.', 1;
        IF EXISTS (SELECT 1 FROM hr.EmployeeDocument WHERE EmployeeDocumentId = @EmployeeDocumentId AND IsIdentity = 1)
            EXEC auth.usp_Access_Require @ActorUserId, N'Identity.Manage', @EmployeeId;
        UPDATE hr.EmployeeDocument SET IsDeleted = 1, ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE EmployeeId = @EmployeeId AND EmployeeDocumentId = @EmployeeDocumentId AND RowVer = @RowVer AND IsDeleted = 0;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Delete', N'hr.EmployeeDocument', CONVERT(NVARCHAR(50), @EmployeeDocumentId));
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

-- Exit administration records dates and clearance. Settlement and offboarding
-- policy belong to the exit/payroll phases and are not inferred here.
CREATE OR ALTER PROCEDURE hr.usp_ExitRequest_Get
    @ActorUserId INT,
    @ExitRequestId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Exit.Read', @List = 1;
    SELECT x.ExitRequestId, x.EmployeeId, x.RequestDate, x.ProposedLastWorkingDate,
           x.LastWorkingDate, x.ClosedAtUtc, x.RowVer
    FROM hr.ExitRequest AS x
    JOIN hr.ufn_EmployeeScope(@ActorUserId, N'Exit.Read') AS s ON s.EmployeeId = x.EmployeeId
    WHERE x.ExitRequestId = @ExitRequestId;
    IF @@ROWCOUNT = 0 THROW 50404, 'Exit request not found.', 1;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_ExitRequest_Search
    @ActorUserId INT,
    @EmployeeId INT = NULL,
    @PageNumber INT = 1,
    @PageSize INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Exit.Read', @List = 1;
    SET @PageNumber = CASE WHEN @PageNumber > 0 THEN @PageNumber ELSE 1 END;
    SET @PageSize = CASE WHEN @PageSize > 100 THEN 100 WHEN @PageSize > 0 THEN @PageSize ELSE 20 END;
    SELECT x.ExitRequestId, x.EmployeeId, x.RequestDate, x.ProposedLastWorkingDate,
           x.LastWorkingDate, x.ClosedAtUtc, x.RowVer, COUNT(*) OVER () AS TotalCount
    FROM hr.ExitRequest AS x
    JOIN hr.ufn_EmployeeScope(@ActorUserId, N'Exit.Read') AS s ON s.EmployeeId = x.EmployeeId
    WHERE (@EmployeeId IS NULL OR x.EmployeeId = @EmployeeId)
    ORDER BY x.RequestDate DESC, x.ExitRequestId DESC
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_ExitRequest_Create
    @ActorUserId INT,
    @RequestDate DATE,
    @ProposedLastWorkingDate DATE = NULL,
    @EmployeeId INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        IF @EmployeeId IS NULL
        BEGIN
            SELECT @EmployeeId = EmployeeId FROM auth.AppUser WHERE UserId = @ActorUserId;
            IF @EmployeeId IS NULL THROW 50403, 'Employee link required.', 1;
            EXEC auth.usp_Access_Require @ActorUserId, N'Exit.Request', @EmployeeId;
        END
        ELSE
        BEGIN
            EXEC auth.usp_Access_Require @ActorUserId, N'Exit.Manage', @EmployeeId;
        END;
        INSERT INTO hr.ExitRequest (EmployeeId, RequestDate, ProposedLastWorkingDate, CreatedBy)
        VALUES (@EmployeeId, @RequestDate, @ProposedLastWorkingDate, @ActorUserId);
        DECLARE @ExitRequestId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'hr.ExitRequest', CONVERT(NVARCHAR(50), @ExitRequestId));
        SELECT ExitRequestId, RowVer FROM hr.ExitRequest WHERE ExitRequestId = @ExitRequestId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_ExitRequest_Update
    @ActorUserId INT,
    @EmployeeId INT,
    @ExitRequestId INT,
    @RowVer BINARY(8),
    @ProposedLastWorkingDate DATE,
    @LastWorkingDate DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Exit.Manage', @EmployeeId;
        IF NOT EXISTS (SELECT 1 FROM hr.ExitRequest WITH (UPDLOCK, HOLDLOCK) WHERE ExitRequestId = @ExitRequestId AND EmployeeId = @EmployeeId AND ClosedAtUtc IS NULL)
            THROW 50404, 'Record not found.', 1;
        IF @LastWorkingDate < (SELECT DateOfJoining FROM hr.Employee WHERE EmployeeId = @EmployeeId)
            THROW 50409, 'Last working date precedes joining.', 1;
        UPDATE hr.ExitRequest SET
            ProposedLastWorkingDate = @ProposedLastWorkingDate,
            LastWorkingDate = @LastWorkingDate,
            ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE ExitRequestId = @ExitRequestId AND RowVer = @RowVer AND EmployeeId = @EmployeeId;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Update', N'hr.ExitRequest', CONVERT(NVARCHAR(50), @ExitRequestId));
        SELECT ExitRequestId, RowVer FROM hr.ExitRequest WHERE ExitRequestId = @ExitRequestId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_ClearanceItem_Search
    @ActorUserId INT,
    @EmployeeId INT,
    @ExitRequestId INT,
    @PageNumber INT = 1,
    @PageSize INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Exit.Read', @EmployeeId;
    SET @PageNumber = CASE WHEN @PageNumber > 0 THEN @PageNumber ELSE 1 END;
    SET @PageSize = CASE WHEN @PageSize > 100 THEN 100 WHEN @PageSize > 0 THEN @PageSize ELSE 20 END;
    SELECT c.ClearanceItemId, c.ExitRequestId, c.Name, c.CompletedAtUtc, c.RowVer,
           COUNT(*) OVER () AS TotalCount
    FROM hr.ClearanceItem AS c
    JOIN hr.ExitRequest AS x ON x.ExitRequestId = c.ExitRequestId
    WHERE x.EmployeeId = @EmployeeId AND x.ExitRequestId = @ExitRequestId
      AND EXISTS (SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId, N'Exit.Read') WHERE EmployeeId = x.EmployeeId)
    ORDER BY c.ClearanceItemId
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_ClearanceItem_Create
    @ActorUserId INT,
    @EmployeeId INT,
    @ExitRequestId INT,
    @Name NVARCHAR(150),
    @AssignedUserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Exit.Manage', @EmployeeId;
        IF NOT EXISTS (SELECT 1 FROM hr.ExitRequest WITH (UPDLOCK, HOLDLOCK) WHERE ExitRequestId = @ExitRequestId AND EmployeeId = @EmployeeId AND ClosedAtUtc IS NULL)
            THROW 50404, 'Record not found.', 1;
        IF NULLIF(TRIM(@Name), N'') IS NULL
            THROW 50409, 'Required text is missing.', 1;
        IF NOT EXISTS (SELECT 1 FROM hr.ufn_EmployeeScope(@AssignedUserId, N'Exit.Clear') WHERE EmployeeId = @EmployeeId)
            THROW 50409, 'Invalid clearance assignee.', 1;
        INSERT INTO hr.ClearanceItem (ExitRequestId, Name, AssignedUserId, CreatedBy)
        VALUES (@ExitRequestId, @Name, @AssignedUserId, @ActorUserId);
        DECLARE @ClearanceItemId INT = CONVERT(INT, SCOPE_IDENTITY());
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'hr.ClearanceItem', CONVERT(NVARCHAR(50), @ClearanceItemId));
        SELECT ClearanceItemId, RowVer FROM hr.ClearanceItem WHERE ClearanceItemId = @ClearanceItemId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE hr.usp_ClearanceItem_Complete
    @ActorUserId INT,
    @EmployeeId INT,
    @ExitRequestId INT,
    @ClearanceItemId INT,
    @RowVer BINARY(8)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Exit.Clear', @EmployeeId;
        IF NOT EXISTS (SELECT 1 FROM hr.ExitRequest WITH (UPDLOCK, HOLDLOCK) WHERE ExitRequestId = @ExitRequestId AND EmployeeId = @EmployeeId AND ClosedAtUtc IS NULL)
            THROW 50404, 'Record not found.', 1;
        UPDATE hr.ClearanceItem
        SET CompletedAtUtc = SYSUTCDATETIME(), ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE ClearanceItemId = @ClearanceItemId AND ExitRequestId = @ExitRequestId
          AND AssignedUserId = @ActorUserId AND RowVer = @RowVer AND CompletedAtUtc IS NULL;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Approve', N'hr.ClearanceItem', CONVERT(NVARCHAR(50), @ClearanceItemId));
        SELECT ClearanceItemId, RowVer FROM hr.ClearanceItem WHERE ClearanceItemId = @ClearanceItemId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
