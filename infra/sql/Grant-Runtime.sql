SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF DB_NAME() NOT IN (N'HRMS_Dev',N'HRMS_Prod') OR DATABASE_PRINCIPAL_ID(N'app_executor') IS NULL
    THROW 50409, 'Unexpected database or missing app_executor.', 1;
IF @Name NOT IN (N'hrms_web',N'hrms_stage') OR @ObjectId IS NULL
    THROW 50409, 'Invalid identity.', 1;
DECLARE @Sid BINARY(16) = CONVERT(BINARY(16), @ObjectId);
IF DATABASE_PRINCIPAL_ID(@Name) IS NULL
BEGIN
    DECLARE @Create NVARCHAR(500) = N'CREATE USER ' + QUOTENAME(@Name) +
        N' WITH SID = ' + CONVERT(NVARCHAR(34), @Sid, 1) + N', TYPE = E';
    EXEC sys.sp_executesql @Create;
END;
DECLARE @Id INT = DATABASE_PRINCIPAL_ID(@Name);
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE principal_id=@Id AND type='E' AND sid=@Sid)
   OR EXISTS (SELECT 1 FROM sys.database_role_members WHERE member_principal_id=@Id AND role_principal_id<>DATABASE_PRINCIPAL_ID(N'app_executor'))
   OR EXISTS (SELECT 1 FROM sys.database_permissions WHERE grantee_principal_id=@Id AND state IN ('G','W') AND permission_name<>N'CONNECT')
    THROW 50409, 'Unexpected runtime identity or privileges. DBA review required.', 1;
IF NOT EXISTS (SELECT 1 FROM sys.database_role_members WHERE member_principal_id=@Id AND role_principal_id=DATABASE_PRINCIPAL_ID(N'app_executor'))
BEGIN
    DECLARE @Add NVARCHAR(500) = N'ALTER ROLE app_executor ADD MEMBER ' + QUOTENAME(@Name);
    EXEC sys.sp_executesql @Add;
END;
COMMIT;
