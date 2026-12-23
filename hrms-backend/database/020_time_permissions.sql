SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
DECLARE @Grants TABLE (RoleName NVARCHAR(50), Code NVARCHAR(100), DataScope VARCHAR(4));
INSERT @Grants VALUES
    ('Employee','Attendance.Read','Own'),
    ('Employee','Attendance.Punch','Own'),
    ('Employee','Attendance.Request','Own'),
    ('Employee','Leave.Read','Own'),
    ('Employee','Leave.Calendar','Own'),
    ('Manager','Attendance.Read','Own'),
    ('Manager','Attendance.Punch','Own'),
    ('Manager','Attendance.Request','Own'),
    ('Manager','Leave.Read','Own'),
    ('Manager','Leave.Calendar','Own'),
    ('Manager','Attendance.Read','Team'),
    ('Manager','Attendance.Approve','Team'),
    ('Manager','Leave.Read','Team'),
    ('Manager','Leave.Calendar','Team'),
    ('HRAdmin','Attendance.Read','All'),
    ('HRAdmin','Attendance.Approve','All'),
    ('HRAdmin','Leave.Read','All'),
    ('HRAdmin','Leave.Calendar','All'),
    ('HRAdmin','Leave.Manage','All');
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

GRANT EXECUTE ON SCHEMA::att TO app_executor;
GRANT EXECUTE ON SCHEMA::lv TO app_executor;
GO
-- One transaction boundary for time writes, including changes to the calendar during close.
CREATE OR ALTER PROCEDURE att.usp_Period_Guard
    @FromDate DATE = NULL, @ToDate DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @@TRANCOUNT = 0 THROW 50409, 'Transaction required.', 1;
    DECLARE @Result INT;
    EXEC @Result = sys.sp_getapplock @Resource=N'HRMS.Time', @LockMode='Exclusive',
        @LockOwner='Transaction', @LockTimeout=10000;
    IF @Result < 0 THROW 50409, 'Time processing busy.', 1;
    IF EXISTS (SELECT 1 FROM att.PeriodLock WHERE IsLocked=1 AND MonthStart<=COALESCE(@ToDate,@FromDate)
        AND EOMONTH(MonthStart)>=@FromDate) THROW 50409, 'Month is locked.', 1;
END;
GO
