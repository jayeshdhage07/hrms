SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
-- Scope belongs to the role-permission pair. Multiple rows allow Own and Team together.
IF OBJECT_ID(N'auth.RolePermissionScope', N'U') IS NULL
CREATE TABLE auth.RolePermissionScope (
    RoleId INT NOT NULL,
    PermissionId INT NOT NULL,
    DataScope VARCHAR(4) NOT NULL,
    CONSTRAINT PK_RolePermissionScope PRIMARY KEY (RoleId, PermissionId, DataScope),
    CONSTRAINT FK_RolePermissionScope_Grant FOREIGN KEY (RoleId, PermissionId)
        REFERENCES auth.RolePermission (RoleId, PermissionId),
    CONSTRAINT CK_RolePermissionScope_Value CHECK (DataScope IN ('Own', 'Team', 'All'))
);
GO
DECLARE @Grants TABLE (
    RoleName NVARCHAR(50), Code NVARCHAR(100), DataScope VARCHAR(4),
    PRIMARY KEY (RoleName, Code, DataScope)
);
INSERT INTO @Grants (RoleName, Code, DataScope) VALUES
    (N'SuperAdmin', N'Role.Manage', 'All'),
    (N'SuperAdmin', N'Audit.Read', 'All'),
    (N'SuperAdmin', N'Employee.Read.All', 'All'),
    (N'HRAdmin', N'Employee.Read.All', 'All'),
    (N'PayrollAdmin', N'Employee.Read.All', 'All'),
    (N'SuperAdmin', N'Employee.Write', 'All'),
    (N'HRAdmin', N'Employee.Write', 'All'),
    (N'Manager', N'Employee.Read.Team', 'Team'),
    (N'Manager', N'Leave.Apply', 'Own'),
    (N'Employee', N'Leave.Apply', 'Own'),
    (N'HRAdmin', N'Leave.Approve', 'All'),
    (N'Manager', N'Leave.Approve', 'Team'),
    (N'HRAdmin', N'Attendance.Manage', 'All'),
    (N'PayrollAdmin', N'Payroll.Prepare', 'All'),
    (N'PayrollAdmin', N'Payroll.Approve', 'All'),
    (N'SuperAdmin', N'Org.Read', 'All'),
    (N'HRAdmin', N'Org.Read', 'All'),
    (N'PayrollAdmin', N'Org.Read', 'All'),
    (N'Manager', N'Org.Read', 'All'),
    (N'Employee', N'Org.Read', 'All'),
    (N'HRAdmin', N'Org.Manage', 'All'),
    (N'SuperAdmin', N'Holiday.Read', 'All'),
    (N'HRAdmin', N'Holiday.Read', 'All'),
    (N'PayrollAdmin', N'Holiday.Read', 'All'),
    (N'Manager', N'Holiday.Read', 'All'),
    (N'Employee', N'Holiday.Read', 'All'),
    (N'HRAdmin', N'Holiday.Manage', 'All'),
    (N'Manager', N'Employee.Read.Own', 'Own'),
    (N'Employee', N'Employee.Read.Own', 'Own'),
    (N'HRAdmin', N'Identity.Read', 'All'),
    (N'PayrollAdmin', N'Identity.Read', 'All'),
    (N'Manager', N'Identity.Read', 'Own'),
    (N'Employee', N'Identity.Read', 'Own'),
    (N'HRAdmin', N'Identity.Manage', 'All'),
    (N'HRAdmin', N'Document.Read', 'All'),
    (N'Manager', N'Document.Read', 'Own'),
    (N'Employee', N'Document.Read', 'Own'),
    (N'HRAdmin', N'Document.Manage', 'All'),
    (N'HRAdmin', N'History.Read', 'All'),
    (N'Manager', N'History.Read', 'Own'),
    (N'Employee', N'History.Read', 'Own'),
    (N'HRAdmin', N'Exit.Read', 'All'),
    (N'PayrollAdmin', N'Exit.Read', 'All'),
    (N'Manager', N'Exit.Read', 'Team'),
    (N'Manager', N'Exit.Read', 'Own'),
    (N'Employee', N'Exit.Read', 'Own'),
    (N'Manager', N'Exit.Request', 'Own'),
    (N'Employee', N'Exit.Request', 'Own'),
    (N'HRAdmin', N'Exit.Manage', 'All'),
    (N'HRAdmin', N'Exit.Clear', 'All'),
    (N'Manager', N'Exit.Clear', 'Team');

INSERT INTO auth.Permission (Code)
SELECT DISTINCT g.Code FROM @Grants AS g
WHERE NOT EXISTS (SELECT 1 FROM auth.Permission AS p WHERE p.Code = g.Code);

INSERT INTO auth.RolePermission (RoleId, PermissionId)
SELECT DISTINCT r.RoleId, p.PermissionId
FROM @Grants AS g
JOIN auth.Role AS r ON r.Name = g.RoleName
JOIN auth.Permission AS p ON p.Code = g.Code
WHERE NOT EXISTS (SELECT 1 FROM auth.RolePermission AS rp
    WHERE rp.RoleId = r.RoleId AND rp.PermissionId = p.PermissionId);

INSERT INTO auth.RolePermissionScope (RoleId, PermissionId, DataScope)
SELECT r.RoleId, p.PermissionId, g.DataScope
FROM @Grants AS g
JOIN auth.Role AS r ON r.Name = g.RoleName
JOIN auth.Permission AS p ON p.Code = g.Code
WHERE NOT EXISTS (SELECT 1 FROM auth.RolePermissionScope AS s
    WHERE s.RoleId = r.RoleId AND s.PermissionId = p.PermissionId AND s.DataScope = g.DataScope);
GO
CREATE OR ALTER FUNCTION auth.ufn_Grants(@ActorUserId INT)
RETURNS TABLE
AS RETURN (
    SELECT DISTINCT u.EmployeeId AS ActorEmployeeId, p.Code, s.DataScope
    FROM auth.AppUser AS u WITH (HOLDLOCK)
    JOIN auth.UserRole AS ur WITH (HOLDLOCK) ON ur.UserId = u.UserId
    JOIN auth.RolePermissionScope AS s WITH (HOLDLOCK) ON s.RoleId = ur.RoleId
    JOIN auth.Permission AS p ON p.PermissionId = s.PermissionId
    LEFT JOIN hr.Employee AS linked WITH (HOLDLOCK) ON linked.EmployeeId = u.EmployeeId
    WHERE u.UserId = @ActorUserId AND u.IsActive = 1
      AND (linked.IsDeleted = 0 OR (u.EmployeeId IS NULL AND s.DataScope = 'All'))
);
GO
-- Directory is a virtual group of the three explicitly scoped directory grants.
CREATE OR ALTER FUNCTION hr.ufn_EmployeeScope(@ActorUserId INT, @Code NVARCHAR(100))
RETURNS TABLE
AS RETURN (
    SELECT e.EmployeeId
    FROM hr.Employee AS e WITH (HOLDLOCK)
    WHERE e.IsDeleted = 0 AND EXISTS (
        SELECT 1 FROM auth.ufn_Grants(@ActorUserId) AS g
        WHERE (g.Code = @Code OR (@Code = N'Directory' AND g.Code = N'Employee.Read.' + g.DataScope))
          AND (g.DataScope = 'All'
               OR (g.DataScope = 'Own' AND g.ActorEmployeeId = e.EmployeeId)
               OR (g.DataScope = 'Team' AND g.ActorEmployeeId = e.ManagerId))
    )
);
GO
CREATE OR ALTER PROCEDURE auth.usp_Access_Require
    @ActorUserId INT, @Code NVARCHAR(100), @EmployeeId INT = NULL, @List BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @ActorUserId IS NULL THROW 50401, 'Authentication required.', 1;
    IF NOT EXISTS (
        SELECT 1 FROM auth.ufn_Grants(@ActorUserId) AS g
        WHERE (g.Code = @Code OR (@Code = N'Directory' AND g.Code = N'Employee.Read.' + g.DataScope))
          AND (@List = 1 OR @EmployeeId IS NOT NULL OR g.DataScope = 'All')
    ) THROW 50403, 'Forbidden.', 1;
    IF @EmployeeId IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId, @Code) WHERE EmployeeId = @EmployeeId
    )
    BEGIN
        IF EXISTS (SELECT 1 FROM auth.ufn_Grants(@ActorUserId)
                   WHERE DataScope = 'All' AND (Code = @Code OR (@Code = N'Directory' AND Code = N'Employee.Read.All')))
            THROW 50404, 'Employee not found.', 1;
        THROW 50403, 'Forbidden.', 1;
    END;
END;
GO
