SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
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
          AND (p.Code NOT IN (N'Role.Manage', N'User.Manage', N'Privacy.Manage', N'Org.Read', N'Org.Manage')
               OR j.DataScope = 'All')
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
