SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO

IF COL_LENGTH(N'auth.AppUser', N'RowVer') IS NULL
    ALTER TABLE auth.AppUser ADD CreatedBy INT NULL, ModifiedBy INT NULL,
        ModifiedAtUtc DATETIME2(3) NULL, RowVer ROWVERSION NOT NULL;
IF COL_LENGTH(N'auth.Role', N'RowVer') IS NULL
    ALTER TABLE auth.Role ADD CreatedBy INT NULL, ModifiedBy INT NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_Role_Created DEFAULT SYSUTCDATETIME(),
        ModifiedAtUtc DATETIME2(3) NULL, RowVer ROWVERSION NOT NULL;
IF OBJECT_ID(N'auth.PasswordResetToken', N'U') IS NULL
BEGIN
    CREATE TABLE auth.PasswordResetToken (
        PasswordResetTokenId BIGINT IDENTITY CONSTRAINT PK_PasswordResetToken PRIMARY KEY,
        UserId INT NOT NULL CONSTRAINT FK_Reset_User REFERENCES auth.AppUser(UserId),
        TokenHash BINARY(32) NOT NULL CONSTRAINT UQ_Reset_Hash UNIQUE,
        ExpiresAtUtc DATETIME2(3) NOT NULL,
        ClosedAtUtc DATETIME2(3) NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_Reset_Created DEFAULT SYSUTCDATETIME(),
        CreatedBy INT NULL, ModifiedBy INT NULL, ModifiedAtUtc DATETIME2(3) NULL,
        RowVer ROWVERSION NOT NULL
    );
    CREATE UNIQUE INDEX UQ_Reset_Open ON auth.PasswordResetToken(UserId) WHERE ClosedAtUtc IS NULL;
    CREATE INDEX IX_Reset_User ON auth.PasswordResetToken(UserId);
END;
GO
IF NOT EXISTS (SELECT 1 FROM auth.Permission WHERE Code = N'User.Manage')
    INSERT auth.Permission(Code) VALUES(N'User.Manage');
DECLARE @Role INT = (SELECT RoleId FROM auth.Role WHERE Name = N'SuperAdmin'),
        @Permission INT = (SELECT PermissionId FROM auth.Permission WHERE Code = N'User.Manage');
IF NOT EXISTS (SELECT 1 FROM auth.RolePermission WHERE RoleId = @Role AND PermissionId = @Permission)
    INSERT auth.RolePermission(RoleId, PermissionId) VALUES(@Role, @Permission);
IF NOT EXISTS (SELECT 1 FROM auth.RolePermissionScope WHERE RoleId = @Role AND PermissionId = @Permission AND DataScope = 'All')
    INSERT auth.RolePermissionScope(RoleId, PermissionId, DataScope) VALUES(@Role, @Permission, 'All');
GO
-- Deliberately outside the app_executor schemas. Only the deployment operator runs this.
CREATE OR ALTER PROCEDURE dbo.usp_Administrator_Bootstrap
    @Email NVARCHAR(256), @PasswordHash NVARCHAR(500)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        IF EXISTS (SELECT 1 FROM auth.AppUser WITH (UPDLOCK, HOLDLOCK))
            OR EXISTS (SELECT 1 FROM audit.AuditLog WHERE Action = N'Bootstrap')
            THROW 50409, 'Already initialized.', 1;
        INSERT auth.AppUser(Email, PasswordHash) VALUES(@Email, @PasswordHash);
        DECLARE @Id INT = SCOPE_IDENTITY();
        INSERT auth.UserRole(UserId, RoleId) SELECT @Id, RoleId FROM auth.Role WHERE Name = N'SuperAdmin';
        IF @@ROWCOUNT <> 1 THROW 50409, 'Missing initial role.', 1;
        INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
        VALUES(@Id, N'Bootstrap', N'auth.AppUser', CONVERT(NVARCHAR(50), @Id));
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
