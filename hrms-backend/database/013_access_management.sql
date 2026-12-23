SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE auth.usp_User_Search
    @ActorUserId INT, @PageNumber INT = 1, @PageSize INT = 20, @Id INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'User.Manage';
        IF @PageNumber < 1 OR @PageSize NOT BETWEEN 1 AND 100 THROW 50409, 'Invalid paging.', 1;
        SELECT COUNT(*) FROM auth.AppUser WHERE @Id IS NULL OR UserId = @Id;
        SELECT a.UserId, a.Email, a.EmployeeId, a.IsActive, a.RowVer,
            (SELECT r.RoleId, r.Name FROM auth.UserRole AS ur JOIN auth.Role AS r ON ur.RoleId = r.RoleId
             WHERE ur.UserId = a.UserId ORDER BY r.Name FOR JSON PATH) AS Memberships
        FROM auth.AppUser AS a WHERE @Id IS NULL OR a.UserId = @Id
        ORDER BY a.Email, a.UserId OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
        INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
        VALUES(@ActorUserId, N'ReadUsers', N'auth.AppUser', CONVERT(NVARCHAR(50), @Id));
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE auth.usp_Role_Search
    @ActorUserId INT, @PageNumber INT = 1, @PageSize INT = 20, @Id INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Role.Manage';
        IF @PageNumber < 1 OR @PageSize NOT BETWEEN 1 AND 100 THROW 50409, 'Invalid paging.', 1;
        SELECT COUNT(*) FROM auth.Role WHERE @Id IS NULL OR RoleId = @Id;
        SELECT a.RoleId, a.Name, a.RowVer,
            (SELECT p.Code, s.DataScope FROM auth.RolePermissionScope AS s
             JOIN auth.Permission AS p ON p.PermissionId = s.PermissionId
             WHERE s.RoleId = a.RoleId ORDER BY p.Code, s.DataScope FOR JSON PATH) AS Grants
        FROM auth.Role AS a WHERE @Id IS NULL OR a.RoleId = @Id
        ORDER BY a.Name, a.RoleId OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE auth.usp_Permission_Search
    @ActorUserId INT, @PageNumber INT = 1, @PageSize INT = 20, @Id INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Role.Manage';
        IF @PageNumber < 1 OR @PageSize NOT BETWEEN 1 AND 100 THROW 50409, 'Invalid paging.', 1;
        SELECT COUNT(*) FROM auth.Permission WHERE @Id IS NULL OR PermissionId = @Id;
        SELECT a.PermissionId, a.Code
        FROM auth.Permission AS a WHERE @Id IS NULL OR a.PermissionId = @Id
        ORDER BY a.Code, a.PermissionId OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE auth.usp_User_Create
    @ActorUserId INT, @Email NVARCHAR(256), @PasswordHash NVARCHAR(500), @EmployeeId INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'User.Manage';
        IF @EmployeeId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM hr.Employee WITH (HOLDLOCK)
            WHERE EmployeeId = @EmployeeId AND IsDeleted = 0) THROW 50404, 'Employee not found.', 1;
        INSERT auth.AppUser(Email, PasswordHash, EmployeeId, CreatedBy)
        VALUES(@Email, @PasswordHash, @EmployeeId, @ActorUserId);
        DECLARE @Id INT = SCOPE_IDENTITY();
        INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
        VALUES(@ActorUserId, N'CreateUser', N'auth.AppUser', CONVERT(NVARCHAR(50), @Id));
        SELECT @Id;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
CREATE OR ALTER PROCEDURE auth.usp_Role_Create
    @ActorUserId INT, @Name NVARCHAR(50)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Role.Manage';
        INSERT auth.Role(Name, CreatedBy) VALUES(@Name, @ActorUserId);
        DECLARE @Id INT = SCOPE_IDENTITY();
        INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
        VALUES(@ActorUserId, N'CreateRole', N'auth.Role', CONVERT(NVARCHAR(50), @Id));
        SELECT @Id;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
CREATE OR ALTER PROCEDURE auth.usp_User_Update
    @ActorUserId INT, @Id INT, @RowVer BINARY(8), @IsActive BIT, @EmployeeId INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @LockResult INT;
        EXEC @LockResult = sys.sp_getapplock @Resource = N'auth.management', @LockMode = 'Exclusive', @LockTimeout = 5000;
        IF @LockResult < 0 THROW 50409, 'Access change in progress.', 1;
        EXEC auth.usp_Access_Require @ActorUserId, N'User.Manage';
        IF @Id = @ActorUserId THROW 50403, 'Cannot change own access.', 1;
        IF @EmployeeId IS NOT NULL AND NOT EXISTS (SELECT 1 FROM hr.Employee WITH (HOLDLOCK)
            WHERE EmployeeId = @EmployeeId AND IsDeleted = 0) THROW 50404, 'Employee not found.', 1;
        UPDATE auth.AppUser SET IsActive = @IsActive, EmployeeId = @EmployeeId,
            ModifiedAtUtc = SYSUTCDATETIME(), ModifiedBy = @ActorUserId WHERE UserId = @Id AND RowVer = @RowVer;
        IF @@ROWCOUNT = 0
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM auth.AppUser WHERE UserId = @Id)
                THROW 50404, 'Not found.', 1;
            THROW 50409, 'Stale version.', 1;
        END;
        -- The final active administrator must retain both management capabilities.
        IF NOT EXISTS (
            SELECT 1 FROM auth.AppUser AS u CROSS APPLY auth.ufn_Grants(u.UserId) AS g
            WHERE g.Code IN (N'User.Manage', N'Role.Manage') AND g.DataScope = 'All'
            GROUP BY u.UserId HAVING COUNT(DISTINCT g.Code) = 2
        ) THROW 50409, 'Last administrator required.', 1;
        UPDATE auth.RefreshToken SET RevokedAtUtc = SYSUTCDATETIME() WHERE UserId = @Id AND RevokedAtUtc IS NULL;
        UPDATE auth.PasswordResetToken SET ClosedAtUtc = SYSUTCDATETIME(), ModifiedAtUtc = SYSUTCDATETIME(),
            ModifiedBy = @ActorUserId WHERE UserId = @Id AND ClosedAtUtc IS NULL;
        INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
        VALUES(@ActorUserId, N'UpdateUser', N'auth.AppUser', CONVERT(NVARCHAR(50), @Id));
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
CREATE OR ALTER PROCEDURE auth.usp_User_RevokeSessions
    @ActorUserId INT, @Id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'User.Manage';
        IF NOT EXISTS (SELECT 1 FROM auth.AppUser WITH (UPDLOCK, HOLDLOCK) WHERE UserId = @Id)
            THROW 50404, 'User not found.', 1;
        UPDATE auth.RefreshToken SET RevokedAtUtc = SYSUTCDATETIME() WHERE UserId = @Id AND RevokedAtUtc IS NULL;
        INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
        VALUES(@ActorUserId, N'RevokeSessions', N'auth.AppUser', CONVERT(NVARCHAR(50), @Id));
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
CREATE OR ALTER PROCEDURE auth.usp_User_SetRoles
    @ActorUserId INT, @Id INT, @RowVer BINARY(8), @Roles NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @LockResult INT;
        EXEC @LockResult = sys.sp_getapplock @Resource = N'auth.management', @LockMode = 'Exclusive', @LockTimeout = 5000;
        IF @LockResult < 0 THROW 50409, 'Access change in progress.', 1;
        EXEC auth.usp_Access_Require @ActorUserId, N'Role.Manage';
        IF @ActorUserId = @Id THROW 50403, 'Cannot assign own roles.', 1;
        DECLARE @Ids TABLE(RoleId INT PRIMARY KEY);
        INSERT @Ids SELECT DISTINCT CONVERT(INT, value) FROM OPENJSON(@Roles);
        IF EXISTS (SELECT RoleId FROM @Ids EXCEPT SELECT RoleId FROM auth.Role)
            THROW 50404, 'Role not found.', 1;
        UPDATE auth.AppUser SET ModifiedAtUtc = SYSUTCDATETIME(), ModifiedBy = @ActorUserId
        WHERE UserId = @Id AND RowVer = @RowVer;
        IF @@ROWCOUNT = 0
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM auth.AppUser WHERE UserId = @Id)
                THROW 50404, 'Not found.', 1;
            THROW 50409, 'Stale version.', 1;
        END;
        DELETE FROM auth.UserRole WHERE UserId = @Id AND RoleId NOT IN (SELECT RoleId FROM @Ids);
        INSERT auth.UserRole(UserId, RoleId) SELECT @Id, RoleId FROM @Ids
        EXCEPT SELECT UserId, RoleId FROM auth.UserRole WHERE UserId = @Id;
        -- The final active administrator must retain both management capabilities.
        IF NOT EXISTS (
            SELECT 1 FROM auth.AppUser AS u CROSS APPLY auth.ufn_Grants(u.UserId) AS g
            WHERE g.Code IN (N'User.Manage', N'Role.Manage') AND g.DataScope = 'All'
            GROUP BY u.UserId HAVING COUNT(DISTINCT g.Code) = 2
        ) THROW 50409, 'Last administrator required.', 1;
        UPDATE auth.RefreshToken SET RevokedAtUtc = SYSUTCDATETIME() WHERE UserId = @Id AND RevokedAtUtc IS NULL;
        INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
        VALUES(@ActorUserId, N'SetRoles', N'auth.AppUser', CONVERT(NVARCHAR(50), @Id));
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
CREATE OR ALTER PROCEDURE auth.usp_Role_SetPermissions
    @ActorUserId INT, @Id INT, @RowVer BINARY(8), @Grants NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @LockResult INT;
        EXEC @LockResult = sys.sp_getapplock @Resource = N'auth.management', @LockMode = 'Exclusive', @LockTimeout = 5000;
        IF @LockResult < 0 THROW 50409, 'Access change in progress.', 1;
        EXEC auth.usp_Access_Require @ActorUserId, N'Role.Manage';
        IF EXISTS (SELECT 1 FROM auth.UserRole WHERE UserId = @ActorUserId AND RoleId = @Id)
            THROW 50403, 'Cannot edit an assigned role of your own.', 1;
        DECLARE @Desired TABLE(PermissionId INT, DataScope VARCHAR(4), PRIMARY KEY(PermissionId, DataScope));
        INSERT @Desired
        SELECT DISTINCT p.PermissionId, j.DataScope
        FROM OPENJSON(@Grants) WITH(Code NVARCHAR(100), DataScope VARCHAR(4)) AS j
        JOIN auth.Permission AS p ON p.Code = j.Code
        WHERE j.DataScope IN ('Own', 'Team', 'All')
          AND (p.Code NOT IN (N'Role.Manage', N'User.Manage') OR j.DataScope = 'All')
          AND (p.Code NOT LIKE N'Employee.Read.%' OR p.Code = N'Employee.Read.' + j.DataScope);
        IF (SELECT COUNT(*) FROM @Desired) <> (SELECT COUNT(*) FROM OPENJSON(@Grants))
            THROW 50409, 'Invalid permission or scope.', 1;
        UPDATE auth.Role SET ModifiedAtUtc = SYSUTCDATETIME(), ModifiedBy = @ActorUserId
        WHERE RoleId = @Id AND RowVer = @RowVer;
        IF @@ROWCOUNT = 0
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM auth.Role WHERE RoleId = @Id)
                THROW 50404, 'Not found.', 1;
            THROW 50409, 'Stale version.', 1;
        END;
        DELETE s FROM auth.RolePermissionScope AS s WHERE s.RoleId = @Id
        AND NOT EXISTS (SELECT 1 FROM @Desired AS d WHERE d.PermissionId = s.PermissionId AND d.DataScope = s.DataScope);
        DELETE FROM auth.RolePermission WHERE RoleId = @Id AND PermissionId NOT IN (SELECT PermissionId FROM @Desired);
        INSERT auth.RolePermission(RoleId, PermissionId) SELECT @Id, PermissionId FROM @Desired
        EXCEPT SELECT RoleId, PermissionId FROM auth.RolePermission WHERE RoleId = @Id;
        INSERT auth.RolePermissionScope(RoleId, PermissionId, DataScope)
        SELECT @Id, PermissionId, DataScope FROM @Desired
        EXCEPT SELECT RoleId, PermissionId, DataScope FROM auth.RolePermissionScope WHERE RoleId = @Id;
        -- The final active administrator must retain both management capabilities.
        IF NOT EXISTS (
            SELECT 1 FROM auth.AppUser AS u CROSS APPLY auth.ufn_Grants(u.UserId) AS g
            WHERE g.Code IN (N'User.Manage', N'Role.Manage') AND g.DataScope = 'All'
            GROUP BY u.UserId HAVING COUNT(DISTINCT g.Code) = 2
        ) THROW 50409, 'Last administrator required.', 1;
        INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
        VALUES(@ActorUserId, N'SetPermissions', N'auth.Role', CONVERT(NVARCHAR(50), @Id));
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
