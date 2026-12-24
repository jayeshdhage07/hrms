-- Temporary procedure scoped to a single test connection. No DDL or fixtures survive rollback.
CREATE PROCEDURE #AccountFixture
    @Email NVARCHAR(256), @PasswordHash NVARCHAR(500) = NULL, @Expire BIT = 0, @AgeDays INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @@TRANCOUNT = 0 OR DB_NAME() NOT IN (N'HRMS_Dev', N'HRMS_Test')
        THROW 51000, 'Only run transactionally against the local test database.', 1;
    IF @AgeDays IS NOT NULL
    BEGIN
        UPDATE auth.VerifiedSession SET VerifiedAtUtc=DATEADD(DAY,-@AgeDays,SYSUTCDATETIME()),
            EndsAtUtc=DATEADD(DAY,14-@AgeDays,SYSUTCDATETIME())
        WHERE UserId=(SELECT UserId FROM auth.AppUser WHERE Email=@Email);
        RETURN;
    END;
    IF @Expire = 1
    BEGIN
        DECLARE @UserId INT = (SELECT UserId FROM auth.AppUser WHERE Email = @Email);
        UPDATE auth.RefreshToken SET ExpiresAtUtc = DATEADD(SECOND, -1, SYSUTCDATETIME()) WHERE UserId = @UserId;
        UPDATE auth.PasswordResetToken SET ExpiresAtUtc = DATEADD(SECOND, -1, SYSUTCDATETIME()) WHERE UserId = @UserId;
        RETURN;
    END;
    -- Test the real bootstrap on a fresh deployment. On a populated database only add a synthetic administrator.
    DECLARE @Existing INT = (SELECT COUNT(*) FROM auth.AppUser WITH (UPDLOCK, HOLDLOCK));
    IF @Existing > 0
    BEGIN
        INSERT auth.AppUser(Email, PasswordHash) VALUES(@Email, @PasswordHash);
        DECLARE @Id INT = SCOPE_IDENTITY();
        INSERT auth.UserRole(UserId, RoleId) SELECT @Id, RoleId FROM auth.Role WHERE Name = N'SuperAdmin';
    END;
    SELECT @Existing;
END;
