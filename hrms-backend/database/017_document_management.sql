SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
IF COL_LENGTH(N'hr.EmployeeDocument', N'VersionNumber') IS NULL
BEGIN
    ALTER TABLE hr.EmployeeDocument ADD VersionNumber INT NOT NULL CONSTRAINT DF_Document_Version DEFAULT 1,
        KeyVersion NVARCHAR(200) NULL, FileExtension VARCHAR(5) NULL, SizeBytes INT NULL;
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_EmployeeDocument_Prepare
    @ActorUserId INT, @EmployeeId INT, @IsIdentity BIT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Document.Manage', @EmployeeId;
    IF @IsIdentity = 1 EXEC auth.usp_Access_Require @ActorUserId, N'Identity.Manage', @EmployeeId;
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_EmployeeDocument_Register
    @ActorUserId INT, @EmployeeId INT, @DocumentType NVARCHAR(80), @IsIdentity BIT,
    @ReleasedToEmployee BIT, @StorageKey UNIQUEIDENTIFIER, @KeyVersion NVARCHAR(200),
    @FileExtension VARCHAR(5), @SizeBytes INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC hr.usp_EmployeeDocument_Prepare @ActorUserId, @EmployeeId, @IsIdentity;
        IF NULLIF(TRIM(@DocumentType),N'') IS NULL OR @FileExtension NOT IN ('pdf','png','jpeg','jpg')
           OR @SizeBytes NOT BETWEEN 1 AND 10485760 OR NULLIF(@KeyVersion,N'') IS NULL
           THROW 50409, 'Invalid document.', 1;
        DECLARE @Version INT = 1 + ISNULL((SELECT MAX(VersionNumber) FROM hr.EmployeeDocument WITH (UPDLOCK, HOLDLOCK)
            WHERE EmployeeId = @EmployeeId AND DocumentType = @DocumentType),0);
        INSERT hr.EmployeeDocument(EmployeeId, DocumentType, StorageKey, IsIdentity, ReleasedToEmployee,
            VersionNumber, KeyVersion, FileExtension, SizeBytes, CreatedBy)
        VALUES(@EmployeeId, @DocumentType, @StorageKey, @IsIdentity, @ReleasedToEmployee,
            @Version, @KeyVersion, @FileExtension, @SizeBytes, @ActorUserId);
        DECLARE @Id INT = SCOPE_IDENTITY();
        INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
        VALUES(@ActorUserId, N'Create', N'hr.EmployeeDocument', CONVERT(NVARCHAR(50), @Id));
        SELECT EmployeeDocumentId, RowVer FROM hr.EmployeeDocument WHERE EmployeeDocumentId = @Id;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_EmployeeDocument_Page
    @ActorUserId INT, @EmployeeId INT, @Search NVARCHAR(100) = NULL, @PageNumber INT = 1,
    @PageSize INT = 20, @Sort VARCHAR(32) = 'CreatedAtUtc', @Descending BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Document.Read', @EmployeeId;
        IF @Sort NOT IN ('CreatedAtUtc', 'DocumentType') OR @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber < 1
            THROW 50409, 'Invalid page or order.', 1;
        SELECT EmployeeDocumentId, EmployeeId, DocumentType, IsIdentity, ReleasedToEmployee, VersionNumber, CreatedAtUtc, RowVer,
            ROW_NUMBER() OVER (ORDER BY
                CASE WHEN @Sort = 'CreatedAtUtc' AND @Descending = 0 THEN CreatedAtUtc END,
                CASE WHEN @Sort = 'CreatedAtUtc' AND @Descending = 1 THEN CreatedAtUtc END DESC,
                CASE WHEN @Sort = 'DocumentType' AND @Descending = 0 THEN DocumentType END,
                CASE WHEN @Sort = 'DocumentType' AND @Descending = 1 THEN DocumentType END DESC,
                EmployeeDocumentId DESC) AS Position
        INTO #Visible FROM hr.EmployeeDocument AS d
        WHERE d.EmployeeId = @EmployeeId AND d.IsDeleted = 0
            AND EXISTS (SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId, N'Document.Read') WHERE EmployeeId = d.EmployeeId)
            AND (d.ReleasedToEmployee = 1 OR EXISTS (
                SELECT 1 FROM auth.ufn_Grants(@ActorUserId) WHERE Code = N'Document.Read' AND DataScope = 'All'))
            AND (d.IsIdentity = 0 OR EXISTS (
                SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId, N'Identity.Read') WHERE EmployeeId = d.EmployeeId))
            AND (@Search IS NULL OR CHARINDEX(@Search, DocumentType) > 0);
        DECLARE @Skip BIGINT = (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize;
        INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
        SELECT @ActorUserId, N'Read', N'hr.EmployeeDocument', CONVERT(NVARCHAR(50), EmployeeDocumentId)
        FROM #Visible WHERE Position BETWEEN @Skip + 1 AND @Skip + @PageSize;
        SELECT COUNT(*) FROM #Visible;
        SELECT EmployeeDocumentId, EmployeeId, DocumentType, IsIdentity, ReleasedToEmployee, VersionNumber, CreatedAtUtc, RowVer
        FROM #Visible WHERE Position BETWEEN @Skip + 1 AND @Skip + @PageSize ORDER BY Position;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_EmployeeDocument_Content
    @ActorUserId INT, @EmployeeDocumentId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @EmployeeId INT = (SELECT EmployeeId FROM hr.EmployeeDocument WITH (HOLDLOCK)
            WHERE EmployeeDocumentId = @EmployeeDocumentId AND IsDeleted = 0);
        IF @EmployeeId IS NULL THROW 50404, 'Document unavailable.', 1;
        EXEC auth.usp_Access_Require @ActorUserId, N'Document.Read', @EmployeeId;
        SELECT EmployeeId, StorageKey, KeyVersion, FileExtension, SizeBytes
        FROM hr.EmployeeDocument AS d WHERE d.EmployeeDocumentId = @EmployeeDocumentId AND d.EmployeeId = @EmployeeId AND d.IsDeleted = 0
            AND EXISTS (SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId, N'Document.Read') WHERE EmployeeId = d.EmployeeId)
            AND (d.ReleasedToEmployee = 1 OR EXISTS (
                SELECT 1 FROM auth.ufn_Grants(@ActorUserId) WHERE Code = N'Document.Read' AND DataScope = 'All'))
            AND (d.IsIdentity = 0 OR EXISTS (
                SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId, N'Identity.Read') WHERE EmployeeId = d.EmployeeId));
        IF @@ROWCOUNT = 0 THROW 50404, 'Document unavailable.', 1;
        INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
        VALUES(@ActorUserId, N'Download', N'hr.EmployeeDocument', CONVERT(NVARCHAR(50), @EmployeeDocumentId));
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_EmployeeDocument_Retire
    @ActorUserId INT, @EmployeeDocumentId INT, @RowVer BINARY(8)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @EmployeeId INT = (SELECT EmployeeId FROM hr.EmployeeDocument
        WHERE EmployeeDocumentId = @EmployeeDocumentId AND IsDeleted = 0);
    IF @EmployeeId IS NULL THROW 50404, 'Document unavailable.', 1;
    EXEC hr.usp_EmployeeDocument_Delete @ActorUserId, @EmployeeId, @EmployeeDocumentId, @RowVer;
END;
GO
