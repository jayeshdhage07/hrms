SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;

IF DB_ID() <= 4 THROW 50409, 'A user database is required.', 1;

DECLARE @Result INT;
EXEC @Result = sys.sp_getapplock @Resource = N'HRMS.SchemaVersion',
    @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 15000;
IF @Result < 0 THROW 50409, 'Could not acquire the migration lock.', 1;

IF OBJECT_ID(N'dbo.SchemaVersion', N'U') IS NULL
    CREATE TABLE dbo.SchemaVersion (
        VersionNumber INT NOT NULL CONSTRAINT PK_SchemaVersion PRIMARY KEY,
        FileName NVARCHAR(260) NOT NULL CONSTRAINT UQ_SchemaVersion_FileName UNIQUE,
        Sha256 CHAR(64) NOT NULL,
        AppliedAtUtc DATETIME2(3) NOT NULL CONSTRAINT DF_SchemaVersion_Time DEFAULT SYSUTCDATETIME()
    );

SELECT VersionNumber, FileName, Sha256 FROM dbo.SchemaVersion ORDER BY VersionNumber;
