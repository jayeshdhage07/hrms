SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
IF OBJECT_ID('auth.Authenticator','U') IS NULL
BEGIN
    CREATE TABLE auth.Authenticator(
        UserId INT PRIMARY KEY REFERENCES auth.AppUser(UserId),
        SecretEnvelope VARBINARY(128) NOT NULL, KeyVersion NVARCHAR(200) NOT NULL,
        LastStep BIGINT NOT NULL, CreatedAtUtc DATETIME2(3) NOT NULL DEFAULT SYSUTCDATETIME(),
        ModifiedAtUtc DATETIME2(3) NULL, RowVer ROWVERSION NOT NULL
    );
    CREATE TABLE auth.RecoveryCode(
        UserId INT NOT NULL REFERENCES auth.Authenticator(UserId), CodeHash BINARY(32) NOT NULL,
        UsedAtUtc DATETIME2(3) NULL, PRIMARY KEY(UserId,CodeHash)
    );
    CREATE TABLE auth.VerifiedSession(
        FamilyId UNIQUEIDENTIFIER PRIMARY KEY, UserId INT NOT NULL REFERENCES auth.AppUser(UserId),
        VerifiedAtUtc DATETIME2(3) NOT NULL, EndsAtUtc DATETIME2(3) NOT NULL
    );
    CREATE INDEX IX_VerifiedSession_User ON auth.VerifiedSession(UserId,EndsAtUtc);
END;
GO
CREATE OR ALTER PROCEDURE auth.usp_Authenticator_Get @UserId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SELECT SecretEnvelope,KeyVersion FROM auth.Authenticator WHERE UserId=@UserId;
END;
GO
-- The API verifies the password and authenticator. Serialize enrollment, counter advancement,
-- recovery consumption and token issuance. A bad code counts against the account lockout.
CREATE OR ALTER PROCEDURE auth.usp_Authenticator_Finish
    @UserId INT,@VerifiedHash NVARCHAR(500),@FamilyId UNIQUEIDENTIFIER,@TokenHash BINARY(32),
    @ExpiresAtUtc DATETIME2(3),@Step BIGINT=NULL,@RecoveryHash BINARY(32)=NULL,
    @SecretEnvelope VARBINARY(128)=NULL,@KeyVersion NVARCHAR(200)=NULL,@Codes NVARCHAR(MAX)=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @Ok BIT=0,@Now DATETIME2(3)=SYSUTCDATETIME(),@Last BIGINT;
    BEGIN TRY
        BEGIN TRANSACTION;
        IF NOT EXISTS(SELECT 1 FROM auth.AppUser WITH (UPDLOCK,HOLDLOCK)
            WHERE UserId=@UserId AND IsActive=1 AND PasswordHash=@VerifiedHash
            AND (LockoutEndUtc IS NULL OR LockoutEndUtc<=@Now))
            THROW 50401,'Invalid credentials.',1;
        IF EXISTS(SELECT 1 FROM auth.VerifiedSession WHERE FamilyId=@FamilyId)
            THROW 50401,'Sign in again.',1;
        SELECT @Last=LastStep FROM auth.Authenticator WITH(UPDLOCK,HOLDLOCK) WHERE UserId=@UserId;
        IF @Last IS NULL AND @SecretEnvelope IS NOT NULL AND @Step IS NOT NULL
        BEGIN
            INSERT auth.Authenticator(UserId,SecretEnvelope,KeyVersion,LastStep)
                VALUES(@UserId,@SecretEnvelope,@KeyVersion,@Step);
            INSERT auth.RecoveryCode(UserId,CodeHash)
                SELECT @UserId,CONVERT(BINARY(32),value,2) FROM OPENJSON(@Codes);
            IF @@ROWCOUNT<>10 THROW 50409,'Recovery setup failed.',1;
            INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@UserId,'Enroll','auth.Authenticator',@UserId);
            SET @Ok=1;
        END
        ELSE IF @SecretEnvelope IS NULL AND @Step>@Last
        BEGIN
            UPDATE auth.Authenticator SET LastStep=@Step,ModifiedAtUtc=@Now WHERE UserId=@UserId;
            SET @Ok=1;
        END
        ELSE IF @SecretEnvelope IS NULL AND @RecoveryHash IS NOT NULL
        BEGIN
            UPDATE auth.RecoveryCode SET UsedAtUtc=@Now WHERE UserId=@UserId AND CodeHash=@RecoveryHash AND UsedAtUtc IS NULL;
            IF @@ROWCOUNT=1
            BEGIN
                SET @Ok=1;
                INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@UserId,'Recover','auth.Authenticator',@UserId);
            END;
        END;
        EXEC auth.usp_Session_Login @UserId,@VerifiedHash,@Ok,@TokenHash,@FamilyId,@ExpiresAtUtc;
        IF @Ok=1
            INSERT auth.VerifiedSession(FamilyId,UserId,VerifiedAtUtc,EndsAtUtc) VALUES(@FamilyId,@UserId,@Now,DATEADD(DAY,14,@Now));
        COMMIT TRANSACTION;
        SELECT @Ok;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE auth.usp_Session_Get
    @UserId INT, @FamilyId UNIQUEIDENTIFIER = NULL, @TokenHash VARBINARY(32) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Separation_Expire;
    SELECT u.UserId, u.Email, u.EmployeeId, t.FamilyId, v.VerifiedAtUtc
    FROM auth.AppUser AS u JOIN auth.RefreshToken AS t ON t.UserId = u.UserId
    JOIN auth.VerifiedSession v ON v.UserId=u.UserId AND v.FamilyId=t.FamilyId AND v.EndsAtUtc>SYSUTCDATETIME()
    LEFT JOIN hr.Employee AS e ON e.EmployeeId = u.EmployeeId
    WHERE u.UserId = @UserId AND u.IsActive = 1 AND (u.EmployeeId IS NULL OR (e.IsDeleted = 0 AND (e.DateOfExit IS NULL OR e.DateOfExit>=CONVERT(DATE,DATEADD(MINUTE,330,SYSUTCDATETIME())))))
        AND t.RevokedAtUtc IS NULL AND t.ExpiresAtUtc > SYSUTCDATETIME()
        AND (t.FamilyId = @FamilyId OR t.TokenHash = @TokenHash);
    IF @@ROWCOUNT <> 1 RETURN;
    EXEC auth.usp_User_GetAccess @UserId;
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
        ELSE IF @Expires <= SYSUTCDATETIME() OR NOT EXISTS(SELECT 1 FROM auth.VerifiedSession
            WHERE FamilyId=@FamilyId AND UserId=@UserId AND EndsAtUtc>SYSUTCDATETIME())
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
