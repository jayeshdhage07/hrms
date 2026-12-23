SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
-- Authentication bootstrap procedures resolve their subject from verified credentials
-- or a token hash. Never write token material, IPs, credentials or email to audit.
CREATE OR ALTER PROCEDURE auth.usp_User_GetForLogin
    @Email NVARCHAR(256)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SELECT UserId, EmployeeId, Email, PasswordHash, IsActive, LockoutEndUtc
    FROM auth.AppUser WHERE Email = @Email;
END;
GO

CREATE OR ALTER PROCEDURE auth.usp_User_GetAccess
    @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF NOT EXISTS (SELECT 1 FROM auth.AppUser AS u LEFT JOIN hr.Employee AS e ON e.EmployeeId = u.EmployeeId
        WHERE u.UserId = @UserId AND u.IsActive = 1 AND (u.EmployeeId IS NULL OR e.IsDeleted = 0))
        THROW 50403, 'Forbidden.', 1;
    SELECT r.Name AS RoleName
    FROM auth.UserRole AS ur JOIN auth.Role AS r ON r.RoleId = ur.RoleId
    WHERE ur.UserId = @UserId ORDER BY r.Name;

    SELECT Code AS PermissionCode, DataScope FROM auth.ufn_Grants(@UserId)
    ORDER BY Code, DataScope;
END;
GO

CREATE OR ALTER PROCEDURE auth.usp_User_RecordLogin
    @UserId INT,
    @Succeeded BIT,
    @MaxAttempts INT = 5,
    @LockoutMinutes INT = 15
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        IF ISNULL(@MaxAttempts, 0) < 1 OR ISNULL(@LockoutMinutes, 0) < 1 OR @Succeeded IS NULL
            THROW 50409, 'Invalid login parameters.', 1;
        UPDATE auth.AppUser
        SET FailedLoginCount = CASE WHEN @Succeeded = 1 OR FailedLoginCount + 1 >= @MaxAttempts THEN 0
                                    ELSE FailedLoginCount + 1 END,
            LockoutEndUtc = CASE WHEN @Succeeded = 1 THEN NULL
                                 WHEN FailedLoginCount + 1 >= @MaxAttempts
                                 THEN DATEADD(MINUTE, @LockoutMinutes, SYSUTCDATETIME())
                                 ELSE LockoutEndUtc END
        WHERE UserId = @UserId AND IsActive = 1 AND (LockoutEndUtc IS NULL OR LockoutEndUtc <= SYSUTCDATETIME());
        IF @@ROWCOUNT = 0 THROW 50403, 'Forbidden.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@UserId, IIF(@Succeeded = 1, N'LoginSuccess', N'LoginFailure'), N'auth.AppUser', CONVERT(NVARCHAR(50), @UserId));
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE auth.usp_RefreshToken_Create
    @UserId INT,
    @TokenHash VARBINARY(32),
    @FamilyId UNIQUEIDENTIFIER,
    @ExpiresAtUtc DATETIME2(3),
    @Ip NVARCHAR(45) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        IF NOT EXISTS (SELECT 1 FROM auth.AppUser WITH (HOLDLOCK) WHERE UserId = @UserId AND IsActive = 1)
            THROW 50403, 'Forbidden.', 1;
        IF ISNULL(DATALENGTH(@TokenHash), 0) <> 32 OR @ExpiresAtUtc <= SYSUTCDATETIME()
            THROW 50409, 'Invalid token metadata.', 1;
        IF EXISTS (SELECT 1 FROM auth.RefreshToken WITH (UPDLOCK, HOLDLOCK) WHERE FamilyId = @FamilyId)
            THROW 50409, 'Token family already exists.', 1;
        INSERT INTO auth.RefreshToken (UserId, TokenHash, FamilyId, ExpiresAtUtc)
        VALUES (@UserId, @TokenHash, @FamilyId, @ExpiresAtUtc);
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@UserId, N'CreateToken', N'auth.RefreshToken', CONVERT(NVARCHAR(50), @UserId));
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE auth.usp_RefreshToken_Rotate
    @OldTokenHash VARBINARY(32),
    @NewTokenHash VARBINARY(32),
    @ExpiresAtUtc DATETIME2(3),
    @Ip NVARCHAR(45) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @UserId INT, @FamilyId UNIQUEIDENTIFIER, @Expires DATETIME2(3),
            @Revoked DATETIME2(3), @Status VARCHAR(10) = 'Invalid';
    BEGIN TRY
        BEGIN TRANSACTION;
        SELECT @UserId = UserId, @FamilyId = FamilyId, @Expires = ExpiresAtUtc, @Revoked = RevokedAtUtc
        FROM auth.RefreshToken WITH (UPDLOCK, HOLDLOCK) WHERE TokenHash = @OldTokenHash;
        IF @Revoked IS NOT NULL
        BEGIN
            UPDATE auth.RefreshToken SET RevokedAtUtc = SYSUTCDATETIME()
            WHERE FamilyId = @FamilyId AND RevokedAtUtc IS NULL;
            INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
            VALUES (@UserId, N'RevokeReusedFamily', N'auth.RefreshToken', CONVERT(NVARCHAR(50), @UserId));
            SET @Status = 'Reused';
        END
        ELSE IF @Expires <= SYSUTCDATETIME()
            SET @Status = 'Expired';
        ELSE IF EXISTS (SELECT 1 FROM auth.AppUser WITH (HOLDLOCK) WHERE UserId = @UserId AND IsActive = 1)
        BEGIN
            IF ISNULL(DATALENGTH(@NewTokenHash), 0) <> 32 OR @ExpiresAtUtc <= SYSUTCDATETIME()
                THROW 50409, 'Invalid token metadata.', 1;
            UPDATE auth.RefreshToken SET RevokedAtUtc = SYSUTCDATETIME() WHERE TokenHash = @OldTokenHash;
            INSERT INTO auth.RefreshToken (UserId, TokenHash, FamilyId, ExpiresAtUtc)
            VALUES (@UserId, @NewTokenHash, @FamilyId, @ExpiresAtUtc);
            INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
            VALUES (@UserId, N'RotateToken', N'auth.RefreshToken', CONVERT(NVARCHAR(50), @UserId));
            SET @Status = 'Ok';
        END;
        COMMIT TRANSACTION;
        -- Return after commit so the reuse response cannot undo the family revocation.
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
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @UserId INT, @FamilyId UNIQUEIDENTIFIER;
        SELECT @UserId = UserId, @FamilyId = FamilyId
        FROM auth.RefreshToken WITH (UPDLOCK, HOLDLOCK) WHERE TokenHash = @TokenHash;
        UPDATE auth.RefreshToken SET RevokedAtUtc = SYSUTCDATETIME()
        WHERE FamilyId = @FamilyId AND RevokedAtUtc IS NULL;
        IF @@ROWCOUNT > 0
        BEGIN
            INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
            VALUES (@UserId, N'RevokeFamily', N'auth.RefreshToken', CONVERT(NVARCHAR(50), @UserId));
        END;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

-- No users or memberships are created. The application has no table grants.
IF DATABASE_PRINCIPAL_ID(N'app_executor') IS NULL
    CREATE ROLE app_executor AUTHORIZATION dbo;
GO
GRANT EXECUTE ON SCHEMA::auth TO app_executor;
GRANT EXECUTE ON SCHEMA::org TO app_executor;
GRANT EXECUTE ON SCHEMA::hr TO app_executor;
GO
