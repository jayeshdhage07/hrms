/* 002 Reference procedures: auth, refresh token rotation, RBAC data scope. */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE auth.usp_User_GetForLogin
    @Email NVARCHAR(256)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT UserId, EmployeeId, Email, PasswordHash, IsActive, LockoutEndUtc
    FROM auth.AppUser
    WHERE Email = @Email;
END;
GO
CREATE OR ALTER PROCEDURE auth.usp_User_RecordLogin
    @UserId         INT,
    @Succeeded      BIT,
    @MaxAttempts    INT = 5,
    @LockoutMinutes INT = 15
AS
BEGIN
    SET NOCOUNT ON;
    -- Right-hand expressions use the pre-update values, so this is atomic.
    UPDATE auth.AppUser
    SET FailedLoginCount = CASE WHEN @Succeeded = 1 OR FailedLoginCount + 1 >= @MaxAttempts THEN 0
                                ELSE FailedLoginCount + 1 END,
        LockoutEndUtc    = CASE WHEN @Succeeded = 1 THEN NULL
                                WHEN FailedLoginCount + 1 >= @MaxAttempts
                                    THEN DATEADD(MINUTE, @LockoutMinutes, SYSUTCDATETIME())
                                ELSE LockoutEndUtc END
    WHERE UserId = @UserId;
END;
GO
CREATE OR ALTER PROCEDURE auth.usp_User_GetAccess
    @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT r.Name AS RoleName
    FROM auth.UserRole AS ur
    JOIN auth.Role AS r ON r.RoleId = ur.RoleId
    WHERE ur.UserId = @UserId;

    SELECT DISTINCT p.Code AS PermissionCode
    FROM auth.UserRole AS ur
    JOIN auth.RolePermission AS rp ON rp.RoleId = ur.RoleId
    JOIN auth.Permission AS p ON p.PermissionId = rp.PermissionId
    WHERE ur.UserId = @UserId;
END;
GO
CREATE OR ALTER PROCEDURE auth.usp_RefreshToken_Create
    @UserId       INT,
    @TokenHash    VARBINARY(32),
    @FamilyId     UNIQUEIDENTIFIER,
    @ExpiresAtUtc DATETIME2(3),
    @Ip           NVARCHAR(45) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO auth.RefreshToken (UserId, TokenHash, FamilyId, ExpiresAtUtc, CreatedByIp)
    VALUES (@UserId, @TokenHash, @FamilyId, @ExpiresAtUtc, @Ip);
END;
GO
CREATE OR ALTER PROCEDURE auth.usp_RefreshToken_Rotate
    @OldTokenHash VARBINARY(32),
    @NewTokenHash VARBINARY(32),
    @ExpiresAtUtc DATETIME2(3),
    @Ip           NVARCHAR(45) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @UserId INT, @FamilyId UNIQUEIDENTIFIER, @Expires DATETIME2(3),
            @Revoked DATETIME2(3), @Status VARCHAR(10) = 'Invalid';
    BEGIN TRY
        BEGIN TRANSACTION;

        SELECT @UserId = t.UserId, @FamilyId = t.FamilyId,
               @Expires = t.ExpiresAtUtc, @Revoked = t.RevokedAtUtc
        FROM auth.RefreshToken AS t WITH (UPDLOCK, HOLDLOCK)
        WHERE t.TokenHash = @OldTokenHash;

        IF @Revoked IS NOT NULL
        BEGIN
            -- Reuse of an old token: revoke the whole family.
            UPDATE auth.RefreshToken
            SET RevokedAtUtc = SYSUTCDATETIME()
            WHERE FamilyId = @FamilyId AND RevokedAtUtc IS NULL;
            SET @Status = 'Reused';
        END
        ELSE IF @Expires <= SYSUTCDATETIME()
            SET @Status = 'Expired';
        ELSE IF EXISTS (SELECT 1 FROM auth.AppUser WHERE UserId = @UserId AND IsActive = 1)
        BEGIN
            UPDATE auth.RefreshToken
            SET RevokedAtUtc = SYSUTCDATETIME()
            WHERE TokenHash = @OldTokenHash;

            INSERT INTO auth.RefreshToken (UserId, TokenHash, FamilyId, ExpiresAtUtc, CreatedByIp)
            VALUES (@UserId, @NewTokenHash, @FamilyId, @ExpiresAtUtc, @Ip);
            SET @Status = 'Ok';
        END;

        COMMIT TRANSACTION;
        -- Returned, not thrown, so that a family revocation stays committed.
        SELECT @Status AS Status, CASE WHEN @Status = 'Ok' THEN @UserId END AS UserId;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE auth.usp_RefreshToken_Revoke
    @TokenHash VARBINARY(32)
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE t
    SET t.RevokedAtUtc = SYSUTCDATETIME()
    FROM auth.RefreshToken AS t
    JOIN auth.RefreshToken AS s ON s.FamilyId = t.FamilyId
    WHERE s.TokenHash = @TokenHash AND t.RevokedAtUtc IS NULL;
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_Employee_Search
    @ActorUserId INT,               -- from the access token, never from the request
    @Search      NVARCHAR(100) = NULL,
    @PageNumber  INT = 1,
    @PageSize    INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM auth.AppUser WHERE UserId = @ActorUserId AND IsActive = 1)
        THROW 50403, 'Forbidden.', 1;

    DECLARE @ActorEmployeeId INT =
        (SELECT EmployeeId FROM auth.AppUser WHERE UserId = @ActorUserId);
    DECLARE @ReadAll BIT = 0, @ReadTeam BIT = 0;

    SELECT @ReadAll  = MAX(CASE WHEN p.Code = N'Employee.Read.All'  THEN 1 ELSE 0 END),
           @ReadTeam = MAX(CASE WHEN p.Code = N'Employee.Read.Team' THEN 1 ELSE 0 END)
    FROM auth.UserRole AS ur
    JOIN auth.RolePermission AS rp ON rp.RoleId = ur.RoleId
    JOIN auth.Permission AS p ON p.PermissionId = rp.PermissionId
    WHERE ur.UserId = @ActorUserId;

    SET @PageNumber = CASE WHEN @PageNumber < 1 THEN 1 ELSE @PageNumber END;
    SET @PageSize = CASE WHEN @PageSize < 1 THEN 20 WHEN @PageSize > 100 THEN 100 ELSE @PageSize END;

    SELECT e.EmployeeId, e.EmployeeCode, e.FirstName, e.LastName, e.WorkEmail,
           d.Name AS DepartmentName, COUNT(*) OVER () AS TotalCount
    FROM hr.Employee AS e
    JOIN org.Department AS d ON d.DepartmentId = e.DepartmentId
    WHERE e.IsDeleted = 0
      AND (@ReadAll = 1
           OR e.EmployeeId = @ActorEmployeeId
           OR (@ReadTeam = 1 AND e.ManagerId = @ActorEmployeeId))
      AND (@Search IS NULL
           OR e.EmployeeCode LIKE @Search + N'%'
           OR e.FirstName LIKE @Search + N'%'
           OR e.LastName LIKE @Search + N'%')
    ORDER BY e.EmployeeCode
    OFFSET (@PageNumber - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY
    OPTION (RECOMPILE);
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_Employee_Create
    @ActorUserId    INT,
    @EmployeeCode   NVARCHAR(20),
    @FirstName      NVARCHAR(100),
    @LastName       NVARCHAR(100),
    @WorkEmail      NVARCHAR(256),
    @Gender         CHAR(1),
    @DateOfBirth    DATE,
    @DateOfJoining  DATE,
    @EmploymentType VARCHAR(20),
    @LocationId     INT,
    @DepartmentId   INT,
    @DesignationId  INT,
    @ManagerId      INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF NOT EXISTS (
        SELECT 1
        FROM auth.AppUser AS u
        JOIN auth.UserRole AS ur ON ur.UserId = u.UserId
        JOIN auth.RolePermission AS rp ON rp.RoleId = ur.RoleId
        JOIN auth.Permission AS p ON p.PermissionId = rp.PermissionId
        WHERE u.UserId = @ActorUserId AND u.IsActive = 1 AND p.Code = N'Employee.Write')
        THROW 50403, 'Forbidden.', 1;

    DECLARE @EmployeeId INT;
    BEGIN TRY
        BEGIN TRANSACTION;

        INSERT INTO hr.Employee (EmployeeCode, FirstName, LastName, WorkEmail, Gender, DateOfBirth,
            DateOfJoining, EmploymentType, LocationId, DepartmentId, DesignationId, ManagerId, CreatedBy)
        VALUES (@EmployeeCode, @FirstName, @LastName, @WorkEmail, @Gender, @DateOfBirth,
            @DateOfJoining, @EmploymentType, @LocationId, @DepartmentId, @DesignationId, @ManagerId, @ActorUserId);

        SET @EmployeeId = SCOPE_IDENTITY();

        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Create', N'hr.Employee', CAST(@EmployeeId AS NVARCHAR(50)));

        COMMIT TRANSACTION;
        SELECT @EmployeeId AS EmployeeId;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
