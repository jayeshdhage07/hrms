SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE org.usp_Location_Page
    @ActorUserId INT, @Search NVARCHAR(100) = NULL,
    @PageNumber INT = 1, @PageSize INT = 20, @Sort VARCHAR(32) = 'Name', @Descending BIT = 0, @IsActive BIT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Read';
    IF @PageNumber < 1 OR @PageSize NOT BETWEEN 1 AND 100 OR @Sort IS NULL
        OR @Sort NOT IN ('Name', 'Code', 'IsActive', 'City') THROW 50409, 'Invalid page or order.', 1;
    -- Materialize one authorized snapshot, including when the requested page is empty.
    SELECT LocationId AS Id, Code, Name, City, StateCode, IsActive, RowVer
    INTO #Scoped
    FROM org.Location
    WHERE (@IsActive IS NULL OR IsActive = @IsActive)
        AND (@Search IS NULL OR CHARINDEX(@Search, Code) > 0 OR CHARINDEX(@Search, Name) > 0 OR CHARINDEX(@Search, City) > 0);
    SELECT COUNT(*) FROM #Scoped;
    SELECT Id, Code, Name, City, StateCode, IsActive, RowVer
    FROM #Scoped
    ORDER BY
        CASE WHEN @Sort = 'Name' AND @Descending = 0 THEN Name END ASC,
        CASE WHEN @Sort = 'Name' AND @Descending = 1 THEN Name END DESC,
        CASE WHEN @Sort = 'Code' AND @Descending = 0 THEN Code END ASC,
        CASE WHEN @Sort = 'Code' AND @Descending = 1 THEN Code END DESC,
        CASE WHEN @Sort = 'IsActive' AND @Descending = 0 THEN IsActive END ASC,
        CASE WHEN @Sort = 'IsActive' AND @Descending = 1 THEN IsActive END DESC,
        CASE WHEN @Sort = 'City' AND @Descending = 0 THEN City END ASC,
        CASE WHEN @Sort = 'City' AND @Descending = 1 THEN City END DESC,
        Id
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Department_Page
    @ActorUserId INT, @Search NVARCHAR(100) = NULL,
    @PageNumber INT = 1, @PageSize INT = 20, @Sort VARCHAR(32) = 'Name', @Descending BIT = 0, @IsActive BIT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Read';
    IF @PageNumber < 1 OR @PageSize NOT BETWEEN 1 AND 100 OR @Sort IS NULL
        OR @Sort NOT IN ('Name', 'Code', 'IsActive') THROW 50409, 'Invalid page or order.', 1;
    -- Materialize one authorized snapshot, including when the requested page is empty.
    SELECT DepartmentId AS Id, Code, Name, CAST(NULL AS NVARCHAR(100)) AS City, CAST(NULL AS CHAR(2)) AS StateCode, IsActive, RowVer
    INTO #Scoped
    FROM org.Department
    WHERE (@IsActive IS NULL OR IsActive = @IsActive)
        AND (@Search IS NULL OR CHARINDEX(@Search, Code) > 0 OR CHARINDEX(@Search, Name) > 0);
    SELECT COUNT(*) FROM #Scoped;
    SELECT Id, Code, Name, City, StateCode, IsActive, RowVer
    FROM #Scoped
    ORDER BY
        CASE WHEN @Sort = 'Name' AND @Descending = 0 THEN Name END ASC,
        CASE WHEN @Sort = 'Name' AND @Descending = 1 THEN Name END DESC,
        CASE WHEN @Sort = 'Code' AND @Descending = 0 THEN Code END ASC,
        CASE WHEN @Sort = 'Code' AND @Descending = 1 THEN Code END DESC,
        CASE WHEN @Sort = 'IsActive' AND @Descending = 0 THEN IsActive END ASC,
        CASE WHEN @Sort = 'IsActive' AND @Descending = 1 THEN IsActive END DESC,
        Id
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO

CREATE OR ALTER PROCEDURE org.usp_Designation_Page
    @ActorUserId INT, @Search NVARCHAR(100) = NULL,
    @PageNumber INT = 1, @PageSize INT = 20, @Sort VARCHAR(32) = 'Name', @Descending BIT = 0, @IsActive BIT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Read';
    IF @PageNumber < 1 OR @PageSize NOT BETWEEN 1 AND 100 OR @Sort IS NULL
        OR @Sort NOT IN ('Name', 'Code', 'IsActive') THROW 50409, 'Invalid page or order.', 1;
    -- Materialize one authorized snapshot, including when the requested page is empty.
    SELECT DesignationId AS Id, Code, Name, CAST(NULL AS NVARCHAR(100)) AS City, CAST(NULL AS CHAR(2)) AS StateCode, IsActive, RowVer
    INTO #Scoped
    FROM org.Designation
    WHERE (@IsActive IS NULL OR IsActive = @IsActive)
        AND (@Search IS NULL OR CHARINDEX(@Search, Code) > 0 OR CHARINDEX(@Search, Name) > 0);
    SELECT COUNT(*) FROM #Scoped;
    SELECT Id, Code, Name, City, StateCode, IsActive, RowVer
    FROM #Scoped
    ORDER BY
        CASE WHEN @Sort = 'Name' AND @Descending = 0 THEN Name END ASC,
        CASE WHEN @Sort = 'Name' AND @Descending = 1 THEN Name END DESC,
        CASE WHEN @Sort = 'Code' AND @Descending = 0 THEN Code END ASC,
        CASE WHEN @Sort = 'Code' AND @Descending = 1 THEN Code END DESC,
        CASE WHEN @Sort = 'IsActive' AND @Descending = 0 THEN IsActive END ASC,
        CASE WHEN @Sort = 'IsActive' AND @Descending = 1 THEN IsActive END DESC,
        Id
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
