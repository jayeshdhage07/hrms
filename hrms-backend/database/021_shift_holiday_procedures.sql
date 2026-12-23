SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
-- The employee's historical location and local weekday determine the work schedule.
CREATE OR ALTER FUNCTION att.ufn_Schedule(@EmployeeId INT,@D DATE)
RETURNS TABLE AS RETURN (
    SELECT e.EmployeeId,h.LocationId,s.ShiftId,s.Name AS ShiftName,s.StartTime,s.EndTime,s.EndsNextDay,
        CONVERT(BIT,CASE WHEN s.WeeklyOffMask IS NULL THEN NULL
            WHEN s.WeeklyOffMask & POWER(2,((DATEDIFF(DAY,'19000101',@D)%7)+7)%7)>0 THEN 1 ELSE 0 END) AS IsOff,
        CONVERT(BIT,CASE WHEN EXISTS (SELECT 1 FROM org.HolidayCalendar c JOIN org.Holiday d ON d.HolidayCalendarId=c.HolidayCalendarId
            WHERE c.LocationId=h.LocationId AND c.IsActive=1 AND d.IsActive=1 AND d.HolidayDate=@D
            AND c.EffectiveFrom<=@D AND (c.EffectiveTo IS NULL OR c.EffectiveTo>=@D)) THEN 1 ELSE 0 END) AS IsHoliday
    FROM hr.Employee e
    OUTER APPLY (SELECT TOP(1) LocationId FROM hr.EmploymentHistory
        WHERE EmployeeId=e.EmployeeId AND EffectiveFrom<=@D ORDER BY EffectiveFrom DESC,EmploymentHistoryId DESC) h
    LEFT JOIN org.ShiftAssignment a ON a.EmployeeId=e.EmployeeId AND a.IsActive=1
        AND a.EffectiveFrom<=@D AND (a.EffectiveTo IS NULL OR a.EffectiveTo>=@D)
    LEFT JOIN org.Shift s ON s.ShiftId=a.ShiftId AND s.IsActive=1
    WHERE e.EmployeeId=@EmployeeId AND e.IsDeleted=0 AND e.DateOfJoining<=@D AND (e.DateOfExit IS NULL OR e.DateOfExit>=@D)
);
GO
CREATE OR ALTER FUNCTION att.ufn_Dates(@First DATE,@Last DATE)
RETURNS TABLE AS RETURN (
    SELECT DATEADD(DAY,value,@First) AS WorkDate FROM GENERATE_SERIES(0,DATEDIFF(DAY,@First,@Last),1)
);
GO
CREATE OR ALTER TRIGGER org.tr_ShiftAssignment_Time ON org.ShiftAssignment
AFTER INSERT,UPDATE AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC att.usp_Period_Guard;
    IF EXISTS (SELECT 1 FROM inserted i JOIN org.ShiftAssignment a ON i.EmployeeId=a.EmployeeId
        WHERE i.IsActive=1 AND a.IsActive=1 AND i.ShiftAssignmentId<>a.ShiftAssignmentId AND i.EffectiveFrom<=ISNULL(a.EffectiveTo,'99991231') AND a.EffectiveFrom<=ISNULL(i.EffectiveTo,'99991231')) THROW 50409, 'Active ranges overlap.', 1;
    -- An open assignment may be ended prospectively after a month has closed.
    IF EXISTS (SELECT 1 FROM att.PeriodLock p CROSS JOIN inserted i LEFT JOIN deleted o ON o.ShiftAssignmentId=i.ShiftAssignmentId
        WHERE p.IsLocked=1 AND (
            (i.EffectiveFrom<=EOMONTH(p.MonthStart) AND ISNULL(i.EffectiveTo,'99991231')>=p.MonthStart)
            OR (o.EffectiveFrom<=EOMONTH(p.MonthStart) AND ISNULL(o.EffectiveTo,'99991231')>=p.MonthStart))
        AND (o.ShiftAssignmentId IS NULL OR NOT (i.ShiftId=o.ShiftId AND i.EmployeeId=o.EmployeeId AND i.IsActive=o.IsActive
            AND i.EffectiveFrom=o.EffectiveFrom AND ISNULL(i.EffectiveTo,'99991231')>=EOMONTH(p.MonthStart)
            AND ISNULL(o.EffectiveTo,'99991231')>=EOMONTH(p.MonthStart))))
        THROW 50409, 'Schedule affects a closed period.', 1;
END;
GO
CREATE OR ALTER TRIGGER org.tr_HolidayCalendar_Time ON org.HolidayCalendar
AFTER INSERT,UPDATE AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC att.usp_Period_Guard;
    IF EXISTS (SELECT 1 FROM inserted i JOIN org.HolidayCalendar a ON i.LocationId=a.LocationId
        WHERE i.IsActive=1 AND a.IsActive=1 AND i.HolidayCalendarId<>a.HolidayCalendarId AND i.EffectiveFrom<=ISNULL(a.EffectiveTo,'99991231') AND a.EffectiveFrom<=ISNULL(i.EffectiveTo,'99991231')) THROW 50409, 'Active ranges overlap.', 1;
    -- An open assignment may be ended prospectively after a month has closed.
    IF EXISTS (SELECT 1 FROM att.PeriodLock p CROSS JOIN inserted i LEFT JOIN deleted o ON o.HolidayCalendarId=i.HolidayCalendarId
        WHERE p.IsLocked=1 AND (
            (i.EffectiveFrom<=EOMONTH(p.MonthStart) AND ISNULL(i.EffectiveTo,'99991231')>=p.MonthStart)
            OR (o.EffectiveFrom<=EOMONTH(p.MonthStart) AND ISNULL(o.EffectiveTo,'99991231')>=p.MonthStart))
        AND (o.HolidayCalendarId IS NULL OR NOT (i.LocationId=o.LocationId AND i.IsActive=o.IsActive
            AND i.EffectiveFrom=o.EffectiveFrom AND ISNULL(i.EffectiveTo,'99991231')>=EOMONTH(p.MonthStart)
            AND ISNULL(o.EffectiveTo,'99991231')>=EOMONTH(p.MonthStart))))
        THROW 50409, 'Schedule affects a closed period.', 1;
END;
GO
CREATE OR ALTER TRIGGER org.tr_Holiday_Time ON org.Holiday
AFTER INSERT,UPDATE AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC att.usp_Period_Guard;
    IF EXISTS (SELECT 1 FROM att.PeriodLock p JOIN
        (SELECT HolidayDate FROM inserted UNION ALL SELECT HolidayDate FROM deleted) x
        ON x.HolidayDate BETWEEN p.MonthStart AND EOMONTH(p.MonthStart) WHERE p.IsLocked=1)
        THROW 50409, 'Schedule affects a closed period.', 1;
END;
GO
CREATE OR ALTER TRIGGER org.tr_Shift_Time ON org.Shift
AFTER INSERT,UPDATE AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC att.usp_Period_Guard;
    IF EXISTS (SELECT 1 FROM att.PeriodLock p JOIN
        (SELECT ShiftId FROM inserted UNION ALL SELECT ShiftId FROM deleted) x
        ON EXISTS (SELECT 1 FROM att.AttendanceDay d WHERE d.PeriodLockId=p.PeriodLockId AND d.ShiftId=x.ShiftId) WHERE p.IsLocked=1)
        THROW 50409, 'Schedule affects a closed period.', 1;
END;
GO
CREATE OR ALTER PROCEDURE org.usp_Shift_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Read';
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    
    SELECT s.ShiftId AS Id, s.Code, s.Name, s.StartTime, s.EndTime, s.EndsNextDay, s.WeeklyOffMask, s.IsActive, s.RowVer, ROW_NUMBER() OVER (ORDER BY s.Code) AS Seq
    INTO #Rows
    FROM org.Shift s WHERE 1=1
     AND (@Search IS NULL OR CHARINDEX(@Search,s.Code+' '+s.Name)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, Code, Name, StartTime, EndTime, EndsNextDay, WeeklyOffMask, IsActive, RowVer
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE org.usp_ShiftAssignment_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Org.Manage';
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    
    SELECT a.ShiftAssignmentId AS Id, a.EmployeeId, e.EmployeeCode, a.ShiftId, s.Name, a.EffectiveFrom, a.EffectiveTo, a.IsActive, a.RowVer, ROW_NUMBER() OVER (ORDER BY e.EmployeeCode,a.EffectiveFrom DESC,a.ShiftAssignmentId) AS Seq
    INTO #Rows
    FROM org.ShiftAssignment a JOIN org.Shift s ON s.ShiftId=a.ShiftId JOIN hr.Employee e ON e.EmployeeId=a.EmployeeId WHERE e.IsDeleted=0
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode+' '+s.Name)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, EmployeeId, EmployeeCode, ShiftId, Name, EffectiveFrom, EffectiveTo, IsActive, RowVer
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE org.usp_HolidayCalendar_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Holiday.Read';
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    
    SELECT c.HolidayCalendarId AS Id, c.LocationId, l.Name AS LocationName, c.Name, c.EffectiveFrom, c.EffectiveTo, c.IsActive, c.RowVer, ROW_NUMBER() OVER (ORDER BY c.EffectiveFrom DESC,c.HolidayCalendarId) AS Seq
    INTO #Rows
    FROM org.HolidayCalendar c JOIN org.Location l ON l.LocationId=c.LocationId WHERE 1=1
     AND (@Search IS NULL OR CHARINDEX(@Search,l.Name+' '+c.Name)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, LocationId, LocationName, Name, EffectiveFrom, EffectiveTo, IsActive, RowVer
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE org.usp_Holiday_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Holiday.Read';
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    
    SELECT h.HolidayId AS Id, h.HolidayCalendarId, l.Name AS LocationName, h.HolidayDate, h.Name, h.IsActive, h.RowVer, ROW_NUMBER() OVER (ORDER BY h.HolidayDate,h.HolidayId) AS Seq
    INTO #Rows
    FROM org.Holiday h JOIN org.HolidayCalendar c ON c.HolidayCalendarId=h.HolidayCalendarId JOIN org.Location l ON l.LocationId=c.LocationId WHERE 1=1
     AND (@Search IS NULL OR CHARINDEX(@Search,l.Name+' '+h.Name)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, HolidayCalendarId, LocationName, HolidayDate, Name, IsActive, RowVer
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
