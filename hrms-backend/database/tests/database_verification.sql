-- Run only in a local development database using SQLCMD -b -f 65001.
-- Synthetic fixtures and their audit entries are rolled back. Identity values may advance.
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
GO
IF DB_ID() <= 4 OR NOT EXISTS (SELECT 1 FROM dbo.SchemaVersion WHERE VersionNumber = 44)
    THROW 51000, 'Migrations 001-044 must be applied first.', 1;
IF EXISTS (
    SELECT 1 FROM sys.database_permissions AS p
    WHERE p.grantee_principal_id = DATABASE_PRINCIPAL_ID(N'app_executor')
      AND p.state IN ('G','W') AND p.permission_name IN ('SELECT','INSERT','UPDATE','DELETE','CONTROL')
) THROW 51000, 'Application role has direct data access.', 1;
IF EXISTS (SELECT 1 FROM auth.RolePermission AS rp
           WHERE NOT EXISTS (SELECT 1 FROM auth.RolePermissionScope AS s
                             WHERE s.RoleId = rp.RoleId AND s.PermissionId = rp.PermissionId))
    THROW 51000, 'Grant without scope.', 1;
IF EXISTS (SELECT 1 FROM sys.database_permissions
    WHERE grantee_principal_id=DATABASE_PRINCIPAL_ID(N'app_executor') AND state IN ('G','W')
    AND permission_name='EXECUTE' AND (class<>1 OR major_id=OBJECT_ID('dbo.usp_Administrator_Bootstrap')))
    THROW 51000,'Broad or bootstrap execution grant.',1;
PRINT 'PASS application role and permission scopes';
GO
CREATE PROCEDURE #Fixture
    @Hr INT OUTPUT, @Manager INT OUTPUT, @Staff INT OUTPUT, @LeadId INT OUTPUT,
    @OwnId INT OUTPUT, @OtherId INT OUTPUT, @Location INT OUTPUT,
    @Department INT OUTPUT, @Designation INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF @@TRANCOUNT = 0 THROW 51000, 'Fixture requires a transaction.', 1;
    INSERT INTO auth.AppUser (Email, PasswordHash)
    VALUES (N'phase3-hr@example.invalid', NEWID());
    SET @Hr = SCOPE_IDENTITY();
    INSERT INTO auth.UserRole (UserId, RoleId)
    SELECT @Hr, RoleId FROM auth.Role WHERE Name = N'HRAdmin';

    DECLARE @New TABLE (Id INT, Version BINARY(8));
    INSERT INTO @New EXEC org.usp_Location_Create @Hr, N'P3TEST', N'चाचणी', N'पुणे', 'MH';
    SELECT @Location = LocationId FROM org.Location WHERE Code = N'P3TEST' AND Name = N'चाचणी';
    IF @Location IS NULL THROW 51000, 'Unicode round trip failed.', 1;
    INSERT INTO @New EXEC org.usp_Department_Create @Hr, N'P3TEST', N'Test department';
    SELECT @Department = DepartmentId FROM org.Department WHERE Code = N'P3TEST';
    INSERT INTO @New EXEC org.usp_Designation_Create @Hr, N'P3TEST', N'Test designation';
    SELECT @Designation = DesignationId FROM org.Designation WHERE Code = N'P3TEST';

    INSERT INTO @New EXEC hr.usp_Employee_Create @Hr, N'P3LEAD', N'Test', N'Lead',
        N'phase3-lead@example.invalid','O','19900101','20200101','Permanent',@Location,@Department,@Designation;
    SELECT @LeadId = EmployeeId FROM hr.Employee WHERE EmployeeCode = N'P3LEAD';
    INSERT INTO @New EXEC hr.usp_Employee_Create @Hr, N'P3STAFF', N'Test', N'Staff',
        N'phase3-staff@example.invalid','O','19900101','20200101','Permanent',@Location,@Department,@Designation,@LeadId;
    SELECT @OwnId = EmployeeId FROM hr.Employee WHERE EmployeeCode = N'P3STAFF';
    INSERT INTO @New EXEC hr.usp_Employee_Create @Hr, N'P3OTHER', N'Test', N'Other',
        N'phase3-other@example.invalid','O','19900101','20200101','Permanent',@Location,@Department,@Designation;
    SELECT @OtherId = EmployeeId FROM hr.Employee WHERE EmployeeCode = N'P3OTHER';

    INSERT INTO auth.AppUser (EmployeeId, Email, PasswordHash)
    VALUES (@LeadId, N'phase3-lead@example.invalid', NEWID());
    SET @Manager = SCOPE_IDENTITY();
    INSERT INTO auth.AppUser (EmployeeId, Email, PasswordHash)
    VALUES (@OwnId, N'phase3-staff@example.invalid', NEWID());
    SET @Staff = SCOPE_IDENTITY();
    INSERT INTO auth.UserRole (UserId, RoleId)
    SELECT @Manager, RoleId FROM auth.Role WHERE Name = N'Manager'
    UNION ALL SELECT @Staff, RoleId FROM auth.Role WHERE Name = N'Employee';
END;
GO
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @Hr INT, @Manager INT, @Staff INT, @LeadId INT, @OwnId INT, @OtherId INT,
            @Location INT, @Department INT, @Designation INT;
    EXEC #Fixture @Hr OUTPUT, @Manager OUTPUT, @Staff OUTPUT, @LeadId OUTPUT, @OwnId OUTPUT,
        @OtherId OUTPUT, @Location OUTPUT, @Department OUTPUT, @Designation OUTPUT;

    DECLARE @Results TABLE (
        EmployeeId INT, Code NVARCHAR(20), FirstName NVARCHAR(100), LastName NVARCHAR(100), WorkEmail NVARCHAR(256),
        Joined DATE, Exited DATE, EmploymentType VARCHAR(20), LocationId INT, DepartmentId INT,
        DepartmentName NVARCHAR(100), DesignationId INT, ManagerId INT, GradeId INT, Version BINARY(8), TotalCount INT
    );
    INSERT INTO @Results EXEC hr.usp_Employee_Search @Staff, N'P3', NULL, NULL;
    IF (SELECT COUNT(*) FROM @Results) <> 1 OR NOT EXISTS (
        SELECT 1 FROM @Results WHERE EmployeeId = @OwnId AND TotalCount = 1)
        THROW 51000, 'Own scope incorrect.', 1;
    INSERT INTO @Results EXEC hr.usp_Employee_Search @Manager, N'P3';
    IF (SELECT COUNT(*) FROM @Results WHERE TotalCount = 2 AND EmployeeId IN (@LeadId, @OwnId)) <> 2
        OR EXISTS (SELECT 1 FROM @Results WHERE EmployeeId = @OtherId)
        THROW 51000, 'Team scope incorrect.', 1;
    INSERT INTO @Results EXEC hr.usp_Employee_Search @Hr, N'P3';
    IF (SELECT COUNT(*) FROM @Results WHERE TotalCount = 3) <> 3
        THROW 51000, 'All scope incorrect.', 1;
    PRINT 'PASS Unicode, Own, Team, All and scoped totals';

    INSERT INTO hr.Employee (EmployeeCode,FirstName,LastName,WorkEmail,Gender,DateOfBirth,DateOfJoining,
        EmploymentType,LocationId,DepartmentId,DesignationId,CreatedBy)
    SELECT CONCAT('P3PAGE',value),N'Test',N'Page',CONCAT('phase3-page',value,'@example.invalid'),
        'O','19900101','20200101','Permanent',@Location,@Department,@Designation,@Hr
    FROM GENERATE_SERIES(1,101);
    INSERT INTO @Results EXEC hr.usp_Employee_Search @Hr, N'P3PAGE', 1, 101;
    IF (SELECT COUNT(*) FROM @Results WHERE TotalCount = 101) <> 100
        THROW 51000, 'Paging did not cap at 100.', 1;
    INSERT INTO @Results EXEC hr.usp_Employee_Search @Hr, N'P3PAGE', 2147483647, 100;
    IF (SELECT COUNT(*) FROM @Results) <> 106 THROW 51000, 'Empty page incorrect.', 1;
    PRINT 'PASS page size limit and large page offset';

    DECLARE @New TABLE (Id INT, Version BINARY(8));
    DECLARE @Shift INT, @Calendar INT, @Version BINARY(8), @Key UNIQUEIDENTIFIER = NEWID();
    IF NOT EXISTS (SELECT 1 FROM org.Company)
        INSERT INTO @New EXEC org.usp_Company_Create @Hr, N'Fixture', NULL;
    INSERT INTO @New EXEC org.usp_Grade_Create @Hr, N'P3TEST', N'Fixture';
    INSERT INTO @New EXEC org.usp_Shift_Create @Hr, N'P3TEST', N'Fixture', '22:00','06:00',1,NULL;
    SELECT @Shift = ShiftId FROM org.Shift WHERE Code = N'P3TEST';
    INSERT INTO @New EXEC org.usp_ShiftAssignment_Create @Hr, @OwnId, @Shift, '20240101',NULL;
    INSERT INTO @New EXEC org.usp_HolidayCalendar_Create @Hr, @Location,N'Fixture','20240101','20241231';
    SELECT @Calendar = HolidayCalendarId FROM org.HolidayCalendar WHERE LocationId = @Location;
    INSERT INTO @New EXEC org.usp_Holiday_Create @Hr, @Calendar,'20240401',N'Fixture';
    SELECT @Version = RowVer FROM org.Location WHERE LocationId = @Location;
    INSERT INTO @New EXEC org.usp_Location_Update @Hr, @Location, @Version, N'P3TEST', N'Updated', N'पुणे', 'MH',1;
    IF NOT EXISTS (SELECT 1 FROM org.Location WHERE LocationId = @Location AND RowVer <> @Version)
        THROW 51000, 'Row version was unchanged.', 1;
    PRINT 'PASS masters, shift assignment, holiday and optimistic update';

    DECLARE @Envelope VARBINARY(64) = CRYPT_GEN_RANDOM(64);
    INSERT INTO @New EXEC hr.usp_EmployeeBank_Create @Hr,@OwnId,@Envelope,N'Fixture',N'TEST',N'fixture','20240101',NULL;
    INSERT INTO @New EXEC hr.usp_EmployeeStatutory_Create @Hr,@OwnId,@Envelope,'1234',NULL,NULL,N'fixture','20240101',NULL;
    DECLARE @Bank TABLE (Id INT, EmployeeId INT, Envelope VARBINARY(1024), BankName NVARCHAR(150),
        Ifsc NVARCHAR(20), KeyVersion NVARCHAR(200), StartDate DATE, EndDate DATE, Version BINARY(8));
    INSERT INTO @Bank EXEC hr.usp_EmployeeBank_Get @Staff,@OwnId,'20240201';
    IF NOT EXISTS (SELECT 1 FROM @Bank WHERE Envelope = @Envelope)
        THROW 51000, 'Protected envelope was changed.', 1;
    INSERT INTO @New EXEC hr.usp_EmployeeDocument_Create @Hr,@OwnId,N'Fixture',@Key,1,1;
    DECLARE @Documents TABLE (Id INT, EmployeeId INT, Kind NVARCHAR(80), IsIdentity BIT, Released BIT,
        Created DATETIME2(3), Version BINARY(8), TotalCount INT);
    INSERT INTO @Documents EXEC hr.usp_EmployeeDocument_Search @Staff,@OwnId;
    IF NOT EXISTS (SELECT 1 FROM @Documents WHERE TotalCount = 1) OR
        (SELECT COUNT(*) FROM audit.AuditLog WHERE UserId = @Staff AND Action = N'Read'
            AND EntityName IN (N'hr.EmployeeBank', N'hr.EmployeeDocument')) <> 2
        THROW 51000, 'Sensitive read audit mismatch.', 1;
    PRINT 'PASS protected storage, document scope and read audit';

    DECLARE @ExitId INT, @Item INT;
    INSERT INTO @New EXEC hr.usp_ExitRequest_Create @Staff,'20240401';
    SELECT @ExitId = ExitRequestId FROM hr.ExitRequest WHERE EmployeeId = @OwnId;
    INSERT INTO @New EXEC hr.usp_ClearanceItem_Create @Hr,@OwnId,@ExitId,N'Fixture',@Manager;
    SELECT @Item = ClearanceItemId, @Version = RowVer FROM hr.ClearanceItem WHERE ExitRequestId = @ExitId;
    INSERT INTO @New EXEC hr.usp_ClearanceItem_Complete @Manager,@OwnId,@ExitId,@Item,@Version;
    IF NOT EXISTS (SELECT 1 FROM hr.ClearanceItem WHERE ClearanceItemId = @Item AND CompletedAtUtc IS NOT NULL)
        THROW 51000, 'Clearance failed.', 1;
    SELECT @Version = RowVer FROM hr.Employee WHERE EmployeeId = @OtherId;
    INSERT INTO @New EXEC hr.usp_Employee_Update @Hr,@OtherId,@Version,N'P3OTHER',N'Test',N'Other',
        N'phase3-other@example.invalid','Permanent',@Location,@Department,@Designation,@LeadId,NULL,'20240201';
    IF (SELECT COUNT(*) FROM hr.EmploymentHistory WHERE EmployeeId = @OtherId) <> 2
        THROW 51000, 'Employment history missing.', 1;
    SELECT @Version = RowVer FROM hr.Employee WHERE EmployeeId = @OtherId;
    EXEC hr.usp_Employee_Delete @Hr,@OtherId,@Version;
    IF NOT EXISTS (SELECT 1 FROM hr.Employee WHERE EmployeeId = @OtherId AND IsDeleted = 1)
        OR EXISTS (SELECT 1 FROM hr.ufn_EmployeeScope(@Hr,N'Directory') WHERE EmployeeId = @OtherId)
        THROW 51000, 'Soft deletion failed.', 1;
    PRINT 'PASS exit, assigned clearance, history and soft deletion';

    DECLARE @Family UNIQUEIDENTIFIER = NEWID(), @First VARBINARY(32) = CRYPT_GEN_RANDOM(32),
        @Second VARBINARY(32) = CRYPT_GEN_RANDOM(32), @Expiry DATETIME2(3) = DATEADD(DAY,7,SYSUTCDATETIME());
    DECLARE @Rotation TABLE (Status VARCHAR(10), UserId INT);
    EXEC auth.usp_RefreshToken_Create @Staff,@First,@Family,@Expiry;
    INSERT INTO @Rotation EXEC auth.usp_RefreshToken_Rotate @First,@Second,@Expiry;
    IF NOT EXISTS(SELECT 1 FROM @Rotation WHERE Status='Expired' AND UserId IS NULL)
        THROW 51000,'Unverified family accepted.',1;
    INSERT auth.VerifiedSession(FamilyId,UserId,VerifiedAtUtc,EndsAtUtc)
        VALUES(@Family,@Staff,SYSUTCDATETIME(),DATEADD(DAY,14,SYSUTCDATETIME()));
    INSERT INTO @Rotation EXEC auth.usp_RefreshToken_Rotate @First,@Second,@Expiry;
    INSERT INTO @Rotation EXEC auth.usp_RefreshToken_Rotate @First,@Second,@Expiry;
    IF NOT EXISTS (SELECT 1 FROM @Rotation WHERE Status = 'Ok' AND UserId = @Staff)
        OR NOT EXISTS (SELECT 1 FROM @Rotation WHERE Status = 'Reused' AND UserId IS NULL)
        OR EXISTS (SELECT 1 FROM auth.RefreshToken WHERE FamilyId = @Family AND RevokedAtUtc IS NULL)
        THROW 51000, 'Refresh family was not revoked.', 1;
    PRINT 'PASS refresh rotation and reuse revocation';
    ROLLBACK TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
-- A rejected procedure may roll back its caller's transaction. Isolate each case.
CREATE PROCEDURE #ExpectError @Scenario VARCHAR(40), @Expected INT
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Hr INT, @Manager INT, @Staff INT, @LeadId INT, @OwnId INT, @OtherId INT,
                @Location INT, @Department INT, @Designation INT, @Version BINARY(8);
        EXEC #Fixture @Hr OUTPUT, @Manager OUTPUT, @Staff OUTPUT, @LeadId OUTPUT, @OwnId OUTPUT,
            @OtherId OUTPUT, @Location OUTPUT, @Department OUTPUT, @Designation OUTPUT;
        DECLARE @Ready BIT = 1;
        IF @Scenario = 'Unauthenticated'
            EXEC hr.usp_Employee_Search NULL;
        IF @Scenario = 'Cross employee'
            EXEC hr.usp_Employee_Get @Staff,@OtherId;
        IF @Scenario = 'Manager outside team'
            EXEC hr.usp_Employee_Get @Manager,@OtherId;
        IF @Scenario = 'Manager team identity'
            EXEC hr.usp_EmployeeIdentity_Get @Manager,@OwnId;
        IF @Scenario = 'Unlinked own access'
        BEGIN
            UPDATE auth.AppUser SET EmployeeId = NULL WHERE UserId = @Staff;
            EXEC hr.usp_Employee_Search @Staff;
        END;
        IF @Scenario = 'No implicit self grant'
        BEGIN
            DECLARE @NoAccess INT;
            INSERT INTO auth.AppUser (Email, PasswordHash) VALUES (N'phase3-none@example.invalid', NEWID());
            SET @NoAccess = SCOPE_IDENTITY();
            UPDATE auth.AppUser SET EmployeeId = @OtherId WHERE UserId = @NoAccess;
            EXEC hr.usp_Employee_Get @NoAccess, @OtherId;
        END;
        IF @Scenario = 'Inactive account'
        BEGIN
            UPDATE auth.AppUser SET IsActive = 0 WHERE UserId = @Staff;
            EXEC auth.usp_User_GetAccess @Staff;
        END;
        IF @Scenario = 'Employee writes master'
            EXEC org.usp_Department_Create @Staff,N'P3NEG',N'Test';
        IF @Scenario = 'Stale version'
        BEGIN
            SELECT @Version = RowVer FROM org.Location WHERE LocationId = @Location;
            UPDATE org.Location SET ModifiedAtUtc = SYSUTCDATETIME() WHERE LocationId = @Location;
            EXEC org.usp_Location_Update @Hr,@Location,@Version,N'P3TEST',N'Test',N'Test','MH',1;
        END;
        IF @Scenario = 'Inactive master'
        BEGIN
            UPDATE org.Location SET IsActive = 0 WHERE LocationId = @Location;
            EXEC hr.usp_Employee_Create @Hr,N'P3NEW',N'Test',N'Test',N'phase3-new@example.invalid',
                'O','19900101','20200101','Permanent',@Location,@Department,@Designation;
        END;
        IF @Scenario = 'Circular reporting'
        BEGIN
            SELECT @Version = RowVer FROM hr.Employee WHERE EmployeeId = @LeadId;
            EXEC hr.usp_Employee_Update @Hr,@LeadId,@Version,N'P3LEAD',N'Test',N'Lead',
                N'phase3-lead@example.invalid','Permanent',@Location,@Department,@Designation,@OwnId,NULL,'20240101';
        END;
        IF @Scenario = 'Invalid Aadhaar suffix'
            EXEC hr.usp_EmployeeStatutory_Create @Hr,@OwnId,NULL,'12345',NULL,NULL,N'fixture','20240101',NULL;
        IF @Scenario = 'Missing record'
            EXEC hr.usp_Employee_Get @Hr,-1;

        ROLLBACK TRANSACTION;
        THROW 51000, 'Expected rejection did not occur.', 1;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        IF ISNULL(@Ready,0) = 0 OR ERROR_NUMBER() <> @Expected THROW;
        PRINT CONCAT('PASS ', @Scenario, ' -> ', ERROR_NUMBER());
    END CATCH;
END;
GO
EXEC #ExpectError 'Unauthenticated', 50401;
EXEC #ExpectError 'Cross employee', 50403;
EXEC #ExpectError 'Manager outside team', 50403;
EXEC #ExpectError 'Manager team identity', 50403;
EXEC #ExpectError 'Unlinked own access', 50403;
EXEC #ExpectError 'No implicit self grant', 50403;
EXEC #ExpectError 'Inactive account', 50403;
EXEC #ExpectError 'Employee writes master', 50403;
EXEC #ExpectError 'Stale version', 50409;
EXEC #ExpectError 'Inactive master', 50409;
EXEC #ExpectError 'Circular reporting', 50409;
EXEC #ExpectError 'Invalid Aadhaar suffix', 50409;
EXEC #ExpectError 'Missing record', 50404;
GO
IF @@TRANCOUNT <> 0 OR EXISTS (SELECT 1 FROM auth.AppUser WHERE Email LIKE N'phase3-%@example.invalid')
    THROW 51000, 'Unexpected fixture state.', 1;
PRINT 'PASS rollback verified';
SELECT (SELECT COUNT(*) FROM auth.Role) AS Roles,
       (SELECT COUNT(*) FROM auth.Permission) AS Permissions,
       (SELECT COUNT(*) FROM auth.RolePermission) AS RoleGrants,
       (SELECT COUNT(*) FROM auth.RolePermissionScope) AS GrantScopes,
       (SELECT COUNT(*) FROM pay.StatutoryRate) AS StatutoryRates,
       (SELECT COUNT(*) FROM dbo.SchemaVersion) AS Migrations;
GO
