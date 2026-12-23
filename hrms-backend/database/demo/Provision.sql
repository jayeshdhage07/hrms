-- Temporary, connection-local deployment helper. No database objects or grants are installed.
-- The seed operator provisions only these reserved synthetic logins. No real user is impersonated.
CREATE PROCEDURE #DemoProvision
    @Step VARCHAR(12),
    @Alias VARCHAR(20) = NULL,
    @Hash NVARCHAR(500) = NULL,
    @EmployeeId INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF DB_NAME() <> N'HRMS_Dev' OR CONNECTIONPROPERTY('net_transport') <> N'Shared memory'
        THROW 51001, 'Local HRMS development database required.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.SchemaVersion WHERE VersionNumber = 17)
        THROW 51002, 'Phase 5 migrations required.', 1;
    DECLARE @Resource NVARCHAR(128) = N'HRMS.Demo.Workforce.v1';
    IF @Step = 'Begin'
    BEGIN
        DECLARE @Result INT;
        EXEC @Result = sys.sp_getapplock @Resource = @Resource, @LockMode = 'Exclusive',
            @LockOwner = 'Session', @LockTimeout = 0;
        IF @Result < 0 THROW 51003, 'A seed run is already in progress.', 1;
        IF EXISTS (SELECT 1 FROM audit.AuditLog WHERE Action = 'DemoSeedCompleted' AND EntityName = @Resource)
        BEGIN
            SELECT CAST(0 AS BIT);
            RETURN;
        END;
        IF EXISTS (SELECT 1 FROM org.Company) OR EXISTS (SELECT 1 FROM hr.Employee)
            OR EXISTS (SELECT 1 FROM org.Location) OR EXISTS (SELECT 1 FROM org.Department)
            OR EXISTS (SELECT 1 FROM org.Designation) OR EXISTS (SELECT 1 FROM org.Grade)
            OR EXISTS (SELECT 1 FROM org.Shift) OR EXISTS (SELECT 1 FROM auth.AppUser WHERE Email LIKE N'%@hrms.example')
            THROW 51004, 'Existing business data or reserved email conflict. Nothing imported.', 1;
        SELECT CAST(1 AS BIT);
        RETURN;
    END;

    IF @@TRANCOUNT = 0 OR APPLOCK_MODE('public', @Resource, 'Session') <> 'Exclusive'
        THROW 51005, 'Seed transaction and lock required.', 1;
    IF @Step = 'Complete'
    BEGIN
        IF (SELECT COUNT(*) FROM hr.Employee) <> 50 OR (SELECT COUNT(*) FROM hr.EmployeeDocument) <> 75
            OR (SELECT COUNT(*) FROM hr.EmployeeBank) <> 50 OR (SELECT COUNT(*) FROM hr.EmployeeStatutory) <> 50
            OR (SELECT COUNT(*) FROM hr.EmploymentHistory) <> 80 OR (SELECT COUNT(*) FROM org.ShiftAssignment) <> 50
            OR (SELECT COUNT(*) FROM auth.AppUser WHERE Email LIKE N'%@hrms.example' AND EmployeeId IS NOT NULL) <> 10
            THROW 51006, 'Unexpected demo totals.', 1;
        INSERT audit.AuditLog (Action, EntityName, EntityId) VALUES ('DemoSeedCompleted', @Resource, '1');
        RETURN;
    END;

    DECLARE @Role NVARCHAR(50) = CASE
        WHEN @Alias = 'hradmin' THEN 'HRAdmin'
        WHEN @Alias = 'payroll' THEN 'PayrollAdmin'
        WHEN @Alias IN ('manager01','manager02','manager03') THEN 'Manager'
        WHEN @Alias IN ('employee01','employee02','employee03','employee04','employee05') THEN 'Employee' END;
    IF @Role IS NULL THROW 51007, 'Invalid demo account.', 1;
    DECLARE @Email NVARCHAR(256) = @Alias + N'@hrms.example', @Id INT;
    IF @Step = 'Create'
    BEGIN
        IF @Hash IS NULL OR (@EmployeeId IS NULL AND @Alias <> 'hradmin')
            THROW 51008, 'Invalid demo credentials or employee.', 1;
        INSERT auth.AppUser(Email, PasswordHash, EmployeeId) VALUES(@Email, @Hash, @EmployeeId);
        SET @Id = SCOPE_IDENTITY();
        INSERT auth.UserRole(UserId, RoleId) SELECT @Id, RoleId FROM auth.Role WHERE Name = @Role;
        IF @@ROWCOUNT <> 1 THROW 51009, 'Expected demo role missing.', 1;
        INSERT audit.AuditLog(Action, EntityName, EntityId)
        VALUES ('DemoCreateUser', 'auth.AppUser', @Id), ('DemoAssignRole', 'auth.UserRole', @Id);
        RETURN;
    END;
    IF @Step <> 'Link' OR @Alias <> 'hradmin' OR @EmployeeId IS NULL
        THROW 51010, 'Unexpected demo step.', 1;
    UPDATE auth.AppUser SET EmployeeId = @EmployeeId, ModifiedAtUtc = SYSUTCDATETIME()
    WHERE Email = @Email AND EmployeeId IS NULL AND PasswordHash = @Hash;
    IF @@ROWCOUNT <> 1 THROW 51011, 'Cannot link the demo HR account.', 1;
    INSERT audit.AuditLog(Action, EntityName, EntityId)
    SELECT 'DemoLinkUser', 'auth.AppUser', UserId FROM auth.AppUser WHERE Email = @Email;
END;
