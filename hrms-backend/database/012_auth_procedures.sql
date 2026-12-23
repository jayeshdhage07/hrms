SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE auth.usp_User_Credentials
    @Email NVARCHAR(256) = NULL, @ActorUserId INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SELECT u.UserId, u.PasswordHash, u.Email
    FROM auth.AppUser AS u LEFT JOIN hr.Employee AS e ON e.EmployeeId = u.EmployeeId
    WHERE ((@ActorUserId IS NULL AND u.Email = @Email) OR u.UserId = @ActorUserId)
        AND u.IsActive = 1 AND (u.EmployeeId IS NULL OR e.IsDeleted = 0)
        AND (u.LockoutEndUtc IS NULL OR u.LockoutEndUtc <= SYSUTCDATETIME());
END;
GO

CREATE OR ALTER PROCEDURE auth.usp_Session_Login
    @UserId INT, @VerifiedHash NVARCHAR(500), @Succeeded BIT,
    @TokenHash VARBINARY(32), @FamilyId UNIQUEIDENTIFIER, @ExpiresAtUtc DATETIME2(3)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        -- A concurrent password change or lockout must win over stale verification.
        IF NOT EXISTS (SELECT 1 FROM auth.AppUser WITH (UPDLOCK, HOLDLOCK)
            WHERE UserId = @UserId AND IsActive = 1 AND PasswordHash = @VerifiedHash
            AND (LockoutEndUtc IS NULL OR LockoutEndUtc <= SYSUTCDATETIME()))
            THROW 50401, 'Invalid credentials.', 1;
        EXEC auth.usp_User_RecordLogin @UserId, @Succeeded;
        IF @Succeeded = 1
            EXEC auth.usp_RefreshToken_Create @UserId, @TokenHash, @FamilyId, @ExpiresAtUtc;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE auth.usp_Session_Get
    @UserId INT, @FamilyId UNIQUEIDENTIFIER = NULL, @TokenHash VARBINARY(32) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SELECT u.UserId, u.Email, u.EmployeeId, t.FamilyId
    FROM auth.AppUser AS u JOIN auth.RefreshToken AS t ON t.UserId = u.UserId
    LEFT JOIN hr.Employee AS e ON e.EmployeeId = u.EmployeeId
    WHERE u.UserId = @UserId AND u.IsActive = 1 AND (u.EmployeeId IS NULL OR e.IsDeleted = 0)
        AND t.RevokedAtUtc IS NULL AND t.ExpiresAtUtc > SYSUTCDATETIME()
        AND (t.FamilyId = @FamilyId OR t.TokenHash = @TokenHash);
    IF @@ROWCOUNT <> 1 RETURN;
    EXEC auth.usp_User_GetAccess @UserId;
END;
GO

CREATE OR ALTER PROCEDURE auth.usp_Password_RequestReset
    @Email NVARCHAR(256), @TokenHash VARBINARY(32)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Id INT, @Recipient NVARCHAR(256), @Now DATETIME2(3) = SYSUTCDATETIME();
        SELECT @Id = u.UserId, @Recipient = u.Email FROM auth.AppUser AS u WITH (UPDLOCK, HOLDLOCK)
        LEFT JOIN hr.Employee AS e ON e.EmployeeId = u.EmployeeId
        WHERE u.Email = @Email AND u.IsActive = 1 AND (u.EmployeeId IS NULL OR e.IsDeleted = 0);
        IF @Id IS NOT NULL
        BEGIN
            UPDATE auth.PasswordResetToken SET ClosedAtUtc = @Now, ModifiedAtUtc = @Now
            WHERE UserId = @Id AND ClosedAtUtc IS NULL;
            INSERT auth.PasswordResetToken(UserId, TokenHash, ExpiresAtUtc)
            VALUES(@Id, @TokenHash, DATEADD(MINUTE, 30, @Now));
            INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
            VALUES(NULL, N'RequestReset', N'auth.AppUser', CONVERT(NVARCHAR(50), @Id));
        END;
        SELECT @Recipient;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE auth.usp_Password_Set
    @PasswordHash NVARCHAR(500), @ActorUserId INT = NULL,
    @VerifiedHash NVARCHAR(500) = NULL, @TokenHash VARBINARY(32) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Id INT = @ActorUserId, @Now DATETIME2(3);
        IF @Id IS NULL
            SELECT @Id = UserId FROM auth.PasswordResetToken WHERE TokenHash = @TokenHash;
        IF NOT EXISTS (SELECT 1 FROM auth.AppUser WITH (UPDLOCK, HOLDLOCK)
            WHERE UserId = @Id AND IsActive = 1 AND (@ActorUserId IS NULL OR PasswordHash = @VerifiedHash))
            THROW 50401, 'Invalid credentials.', 1;
        SET @Now = SYSUTCDATETIME();
        UPDATE auth.PasswordResetToken SET ClosedAtUtc = @Now, ModifiedAtUtc = @Now, ModifiedBy = @Id
        WHERE UserId = @Id AND ClosedAtUtc IS NULL
            AND (@ActorUserId IS NOT NULL OR (TokenHash = @TokenHash AND ExpiresAtUtc > @Now));
        IF @@ROWCOUNT = 0 AND @ActorUserId IS NULL THROW 50401, 'Invalid reset link.', 1;
        UPDATE auth.AppUser SET PasswordHash = @PasswordHash, FailedLoginCount = 0, LockoutEndUtc = NULL,
            ModifiedBy = @Id, ModifiedAtUtc = @Now WHERE UserId = @Id;
        UPDATE auth.RefreshToken SET RevokedAtUtc = @Now WHERE UserId = @Id AND RevokedAtUtc IS NULL;
        INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
        VALUES(@Id, IIF(@ActorUserId IS NULL, N'ResetPassword', N'ChangePassword'), N'auth.AppUser', CONVERT(NVARCHAR(50), @Id));
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
