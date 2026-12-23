SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE lv.usp_Calendar_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL, @Day DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Leave.Calendar', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    IF @Month IS NULL OR DAY(@Month)<>1 THROW 50409, 'Month required.', 1;

    SELECT e.EmployeeId, e.EmployeeCode, e.FirstName, e.LastName, d.WorkDate, s.IsHoliday, s.IsOff, x.Morning, x.Afternoon, ROW_NUMBER() OVER (ORDER BY d.WorkDate,e.EmployeeCode) AS Seq
    INTO #Rows
    FROM hr.ufn_EmployeeScope(@ActorUserId,'Leave.Calendar') g JOIN hr.Employee e ON e.EmployeeId=g.EmployeeId
    CROSS JOIN att.ufn_Dates(@Month,EOMONTH(@Month)) d CROSS APPLY att.ufn_Schedule(e.EmployeeId,d.WorkDate) s
    CROSS APPLY (SELECT CONVERT(BIT,ISNULL(MAX(z.Slots & 1),0)) Morning,CONVERT(BIT,ISNULL(MAX(z.Slots & 2),0)) Afternoon
        FROM lv.LeaveRequest q JOIN lv.LeaveDay z ON q.LeaveRequestId=z.LeaveRequestId
        WHERE q.EmployeeId=e.EmployeeId AND q.Status='Approved' AND z.WorkDate=d.WorkDate) x
    WHERE (@Day IS NULL OR d.WorkDate=@Day)
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode+' '+e.FirstName+' '+e.LastName)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT EmployeeId, EmployeeCode, FirstName, LastName, WorkDate, IsHoliday, IsOff, Morning, Afternoon
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE lv.usp_Calendar_Summary
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Leave.Calendar', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    IF @Month IS NULL OR DAY(@Month)<>1 THROW 50409, 'Month required.', 1;
    
    SELECT d.WorkDate, COUNT(*) AS People, SUM(CASE WHEN x.Slots>0 THEN 1 ELSE 0 END) AS OnLeave, SUM(CONVERT(INT,s.IsHoliday)) AS Holidays, COALESCE(SUM(CONVERT(INT,s.IsOff)),0) AS WeeklyOffs, ROW_NUMBER() OVER (ORDER BY d.WorkDate) AS Seq
    INTO #Rows
    FROM hr.ufn_EmployeeScope(@ActorUserId,'Leave.Calendar') g JOIN hr.Employee e ON e.EmployeeId=g.EmployeeId
    CROSS JOIN att.ufn_Dates(@Month,EOMONTH(@Month)) d CROSS APPLY att.ufn_Schedule(e.EmployeeId,d.WorkDate) s
    CROSS APPLY (SELECT MAX(z.Slots) Slots FROM lv.LeaveRequest q JOIN lv.LeaveDay z ON q.LeaveRequestId=z.LeaveRequestId
        WHERE q.EmployeeId=e.EmployeeId AND q.Status='Approved' AND z.WorkDate=d.WorkDate) x
    WHERE (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode+' '+e.FirstName+' '+e.LastName)>0)
    GROUP BY d.WorkDate
    ;
    SELECT COUNT(*) FROM #Rows;
    SELECT WorkDate, People, OnLeave, Holidays, WeeklyOffs
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
