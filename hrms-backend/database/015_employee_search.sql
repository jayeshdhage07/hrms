SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE hr.usp_Employee_Page
    @ActorUserId INT, @Search NVARCHAR(100) = NULL,
    @PageNumber INT = 1, @PageSize INT = 20, @Sort VARCHAR(32) = 'EmployeeCode', @Descending BIT = 0,
    @LocationId INT = NULL, @DepartmentId INT = NULL, @DesignationId INT = NULL, @ManagersOnly BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Directory', @List = 1;
    IF @PageNumber < 1 OR @PageSize NOT BETWEEN 1 AND 100 OR @Sort IS NULL
        OR @Sort NOT IN ('EmployeeCode', 'Name', 'DepartmentName', 'LocationName', 'DesignationName', 'DateOfJoining') THROW 50409, 'Invalid page or order.', 1;
    -- Materialize one authorized snapshot, including when the requested page is empty.
    SELECT e.EmployeeId, e.EmployeeCode, e.FirstName, e.LastName, e.WorkEmail,
        e.DateOfJoining, e.DateOfExit, e.EmploymentType, e.LocationId, l.Name AS LocationName,
        e.DepartmentId, d.Name AS DepartmentName, e.DesignationId, j.Name AS DesignationName,
        e.ManagerId, m.FirstName + N' ' + m.LastName AS ManagerName, e.GradeId, e.RowVer
    INTO #Scoped
    FROM hr.Employee AS e
    JOIN hr.ufn_EmployeeScope(@ActorUserId, N'Directory') AS s ON s.EmployeeId = e.EmployeeId
    JOIN org.Location AS l ON l.LocationId = e.LocationId
    JOIN org.Department AS d ON d.DepartmentId = e.DepartmentId
    JOIN org.Designation AS j ON j.DesignationId = e.DesignationId
    LEFT JOIN hr.Employee AS m ON m.EmployeeId = e.ManagerId AND m.IsDeleted = 0
        AND EXISTS (SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId, N'Directory') WHERE EmployeeId = m.EmployeeId)
    WHERE (@LocationId IS NULL OR e.LocationId = @LocationId)
      AND (@DepartmentId IS NULL OR e.DepartmentId = @DepartmentId)
      AND (@DesignationId IS NULL OR e.DesignationId = @DesignationId)
      AND (@ManagersOnly = 0 OR e.DateOfExit IS NULL)
      AND (@Search IS NULL OR CHARINDEX(@Search, e.EmployeeCode) > 0
        OR CHARINDEX(@Search, e.FirstName + N' ' + e.LastName) > 0
        OR CHARINDEX(@Search, e.WorkEmail) > 0);
    SELECT COUNT(*) FROM #Scoped;
    SELECT EmployeeId, EmployeeCode, FirstName, LastName, WorkEmail, DateOfJoining, DateOfExit, EmploymentType, LocationId, LocationName, DepartmentId, DepartmentName, DesignationId, DesignationName, ManagerId, ManagerName, GradeId, RowVer
    FROM #Scoped
    ORDER BY
        CASE WHEN @Sort = 'EmployeeCode' AND @Descending = 0 THEN EmployeeCode END ASC,
        CASE WHEN @Sort = 'EmployeeCode' AND @Descending = 1 THEN EmployeeCode END DESC,
        CASE WHEN @Sort = 'Name' AND @Descending = 0 THEN FirstName + N' ' + LastName END ASC,
        CASE WHEN @Sort = 'Name' AND @Descending = 1 THEN FirstName + N' ' + LastName END DESC,
        CASE WHEN @Sort = 'DepartmentName' AND @Descending = 0 THEN DepartmentName END ASC,
        CASE WHEN @Sort = 'DepartmentName' AND @Descending = 1 THEN DepartmentName END DESC,
        CASE WHEN @Sort = 'LocationName' AND @Descending = 0 THEN LocationName END ASC,
        CASE WHEN @Sort = 'LocationName' AND @Descending = 1 THEN LocationName END DESC,
        CASE WHEN @Sort = 'DesignationName' AND @Descending = 0 THEN DesignationName END ASC,
        CASE WHEN @Sort = 'DesignationName' AND @Descending = 1 THEN DesignationName END DESC,
        CASE WHEN @Sort = 'DateOfJoining' AND @Descending = 0 THEN DateOfJoining END ASC,
        CASE WHEN @Sort = 'DateOfJoining' AND @Descending = 1 THEN DateOfJoining END DESC,
        EmployeeId
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_Employee_Profile
    @ActorUserId INT, @EmployeeId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Directory', @EmployeeId;
    SELECT e.EmployeeId, e.EmployeeCode, e.FirstName, e.LastName, e.WorkEmail,
        e.DateOfJoining, e.DateOfExit, e.EmploymentType, e.LocationId, l.Name AS LocationName,
        e.DepartmentId, d.Name AS DepartmentName, e.DesignationId, j.Name AS DesignationName,
        e.ManagerId, m.FirstName + N' ' + m.LastName AS ManagerName, e.GradeId, e.RowVer
    FROM hr.Employee AS e
    JOIN hr.ufn_EmployeeScope(@ActorUserId, N'Directory') AS s ON s.EmployeeId = e.EmployeeId
    JOIN org.Location AS l ON l.LocationId = e.LocationId
    JOIN org.Department AS d ON d.DepartmentId = e.DepartmentId
    JOIN org.Designation AS j ON j.DesignationId = e.DesignationId
    LEFT JOIN hr.Employee AS m ON m.EmployeeId = e.ManagerId AND m.IsDeleted = 0
        AND EXISTS (SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId, N'Directory') WHERE EmployeeId = m.EmployeeId)
    WHERE e.EmployeeId = @EmployeeId;
    IF @@ROWCOUNT = 0 THROW 50404, 'Employee not found.', 1;
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_EmploymentHistory_Page
    @ActorUserId INT, @EmployeeId INT, @Search NVARCHAR(100) = NULL,
    @PageNumber INT = 1, @PageSize INT = 20, @Sort VARCHAR(32) = 'EffectiveFrom', @Descending BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'History.Read', @EmployeeId;
    IF @PageNumber < 1 OR @PageSize NOT BETWEEN 1 AND 100 OR @Sort IS NULL
        OR @Sort NOT IN ('EffectiveFrom', 'LocationName', 'DepartmentName', 'DesignationName') THROW 50409, 'Invalid page or order.', 1;
    -- Materialize one authorized snapshot, including when the requested page is empty.
    SELECT h.EmploymentHistoryId, h.EmployeeId, h.LocationId, l.Name AS LocationName,
        h.DepartmentId, d.Name AS DepartmentName, h.DesignationId, j.Name AS DesignationName,
        h.ManagerId, m.FirstName + N' ' + m.LastName AS ManagerName, h.GradeId,
        h.EmploymentType, h.EffectiveFrom, h.RowVer
    INTO #Scoped
    FROM hr.EmploymentHistory AS h
    JOIN hr.ufn_EmployeeScope(@ActorUserId, N'History.Read') AS s ON s.EmployeeId = h.EmployeeId
    JOIN org.Location AS l ON l.LocationId = h.LocationId
    JOIN org.Department AS d ON d.DepartmentId = h.DepartmentId
    JOIN org.Designation AS j ON j.DesignationId = h.DesignationId
    LEFT JOIN hr.Employee AS m ON m.EmployeeId = h.ManagerId
        AND EXISTS (SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId, N'Directory') WHERE EmployeeId = m.EmployeeId)
    WHERE h.EmployeeId = @EmployeeId AND (@Search IS NULL OR CHARINDEX(@Search, l.Name) > 0
        OR CHARINDEX(@Search, d.Name) > 0 OR CHARINDEX(@Search, j.Name) > 0 OR CHARINDEX(@Search, h.EmploymentType) > 0);
    SELECT COUNT(*) FROM #Scoped;
    SELECT EmploymentHistoryId, EmployeeId, LocationId, LocationName, DepartmentId, DepartmentName, DesignationId, DesignationName, ManagerId, ManagerName, GradeId, EmploymentType, EffectiveFrom, RowVer
    FROM #Scoped
    ORDER BY
        CASE WHEN @Sort = 'EffectiveFrom' AND @Descending = 0 THEN EffectiveFrom END ASC,
        CASE WHEN @Sort = 'EffectiveFrom' AND @Descending = 1 THEN EffectiveFrom END DESC,
        CASE WHEN @Sort = 'LocationName' AND @Descending = 0 THEN LocationName END ASC,
        CASE WHEN @Sort = 'LocationName' AND @Descending = 1 THEN LocationName END DESC,
        CASE WHEN @Sort = 'DepartmentName' AND @Descending = 0 THEN DepartmentName END ASC,
        CASE WHEN @Sort = 'DepartmentName' AND @Descending = 1 THEN DepartmentName END DESC,
        CASE WHEN @Sort = 'DesignationName' AND @Descending = 0 THEN DesignationName END ASC,
        CASE WHEN @Sort = 'DesignationName' AND @Descending = 1 THEN DesignationName END DESC,
        EmploymentHistoryId DESC
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
