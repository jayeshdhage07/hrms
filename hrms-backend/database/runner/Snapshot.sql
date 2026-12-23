SELECT (SELECT COUNT_BIG(*) FROM auth.Role) AS Roles,
       (SELECT COUNT_BIG(*) FROM auth.Permission) AS Permissions,
       (SELECT COUNT_BIG(*) FROM auth.RolePermission) AS Grants,
       (SELECT COUNT_BIG(*) FROM pay.StatutoryRate) AS Rates
INTO #BeforeCounts;

SELECT ObjectId = t.object_id, TableRows = SUM(p.rows)
INTO #BeforeReplay
FROM sys.tables AS t
JOIN sys.partitions AS p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
WHERE t.is_ms_shipped = 0
GROUP BY t.object_id;

SELECT object_id AS ObjectId, definition AS Definition
INTO #BeforeModules FROM sys.sql_modules;
