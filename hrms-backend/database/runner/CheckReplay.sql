IF EXISTS (
    SELECT 1 FROM #BeforeCounts
    WHERE Roles <> (SELECT COUNT_BIG(*) FROM auth.Role)
       OR Permissions <> (SELECT COUNT_BIG(*) FROM auth.Permission)
       OR Grants <> (SELECT COUNT_BIG(*) FROM auth.RolePermission)
       OR Rates <> (SELECT COUNT_BIG(*) FROM pay.StatutoryRate)
) THROW 50409, 'Replay changed seed counts.', 1;

IF EXISTS (
    SELECT 1 FROM #BeforeReplay AS b
    FULL JOIN (
        SELECT t.object_id, SUM(p.rows) AS TableRows
        FROM sys.tables AS t
        JOIN sys.partitions AS p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
        WHERE t.is_ms_shipped = 0 GROUP BY t.object_id
    ) AS a ON b.ObjectId = a.object_id
    WHERE b.ObjectId IS NULL OR a.object_id IS NULL OR b.TableRows <> a.TableRows
) THROW 50409, 'Replay changed tables or row counts.', 1;

IF EXISTS (
    SELECT 1 FROM #BeforeModules AS b FULL JOIN sys.sql_modules AS a ON a.object_id = b.ObjectId
    WHERE b.ObjectId IS NULL OR a.object_id IS NULL OR a.definition <> b.Definition
) THROW 50409, 'Replay changed the final procedure definitions.', 1;
