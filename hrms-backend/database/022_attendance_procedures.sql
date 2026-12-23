SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
-- Local overnight punches up to the scheduled end belong to the previous workday.
CREATE OR ALTER FUNCTION att.ufn_WorkDate(@EmployeeId INT,@AtUtc DATETIME2(3),@Direction VARCHAR(3))
RETURNS TABLE AS RETURN (
    SELECT CASE WHEN EXISTS (SELECT 1 FROM att.ufn_Schedule(@EmployeeId,DATEADD(DAY,-1,d.LocalDate)) y
        WHERE y.EndsNextDay=1 AND (d.LocalTime<=y.EndTime OR (@Direction='OUT' AND d.LocalTime<y.StartTime)))
        THEN DATEADD(DAY,-1,d.LocalDate) ELSE d.LocalDate END AS WorkDate
    FROM (SELECT CONVERT(DATE,DATEADD(MINUTE,330,@AtUtc)) LocalDate,
                 CONVERT(TIME,DATEADD(MINUTE,330,@AtUtc)) LocalTime) d
);
GO
CREATE OR ALTER FUNCTION att.ufn_Day(@EmployeeId INT,@D DATE)
RETURNS TABLE AS RETURN (
    SELECT s.EmployeeId,s.LocationId,s.ShiftId,s.ShiftName,s.StartTime,s.EndTime,s.IsOff,s.IsHoliday,
        COALESCE(r.InUtc,p.InUtc) AS InUtc,COALESCE(r.OutUtc,p.OutUtc) AS OutUtc,
        COALESCE(DATEDIFF(MINUTE,r.InUtc,r.OutUtc),p.MinutesWorked,0) AS WorkedMinutes,
        l.LeaveDays,
        CASE WHEN s.IsOff IS NULL OR s.LocationId IS NULL THEN 'Unconfigured'
             WHEN r.InUtc IS NULL AND p.Sources>1 THEN 'Source conflict'
             WHEN r.InUtc IS NULL AND p.Bad=1 THEN 'Missing punch'
             WHEN l.LeaveDays>=1 AND (p.InUtc IS NOT NULL OR r.InUtc IS NOT NULL) THEN 'Leave conflict'
             WHEN r.InUtc IS NOT NULL THEN 'Regularised'
             WHEN p.InUtc IS NOT NULL THEN 'Present'
             WHEN l.LeaveDays>=1 THEN 'Leave'
             WHEN s.IsHoliday=1 THEN 'Holiday' WHEN s.IsOff=1 THEN 'Weekly off'
             WHEN @D>=CONVERT(DATE,DATEADD(MINUTE,330,SYSUTCDATETIME())) THEN 'Scheduled'
             WHEN l.LeaveDays>0 THEN 'Partial absence' ELSE 'Absent' END AS Status
    FROM att.ufn_Schedule(@EmployeeId,@D) s
    OUTER APPLY (SELECT TOP(1) InUtc,OutUtc FROM att.RegularizationRequest
        WHERE EmployeeId=@EmployeeId AND WorkDate=@D AND Status='Approved' ORDER BY RegularizationRequestId DESC) r
    CROSS APPLY (SELECT MIN(CASE WHEN Direction='IN' THEN AtUtc END) InUtc,MAX(CASE WHEN Direction='OUT' THEN AtUtc END) OutUtc,
        COUNT(DISTINCT Source) Sources,
        MAX(CASE WHEN Direction='IN' AND (NextDir IS NULL OR NextDir<>'OUT' OR NextUtc<=AtUtc) THEN 1
            WHEN Direction='OUT' AND (PrevDir IS NULL OR PrevDir<>'IN') THEN 1 ELSE 0 END) Bad,
        SUM(CASE WHEN Direction='IN' AND NextDir='OUT' THEN DATEDIFF(MINUTE,AtUtc,NextUtc) ELSE 0 END) MinutesWorked
        FROM (SELECT Direction,AtUtc,Source,LAG(Direction) OVER(ORDER BY AtUtc,AttendancePunchId) PrevDir,
              LEAD(Direction) OVER(ORDER BY AtUtc,AttendancePunchId) NextDir,LEAD(AtUtc) OVER(ORDER BY AtUtc,AttendancePunchId) NextUtc
              FROM att.AttendancePunch WHERE EmployeeId=@EmployeeId AND WorkDate=@D) punches) p
    CROSS APPLY (SELECT CONVERT(DECIMAL(4,2),ISNULL(SUM(d.Units),0)) LeaveDays
        FROM lv.LeaveDay d JOIN lv.LeaveRequest q ON q.LeaveRequestId=d.LeaveRequestId
        WHERE q.EmployeeId=@EmployeeId AND q.Status='Approved' AND d.WorkDate=@D) l
);
GO
CREATE OR ALTER PROCEDURE att.usp_Punch_Web
    @ActorUserId INT, @Direction VARCHAR(3)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC att.usp_Period_Guard;
        DECLARE @Employee INT=(SELECT EmployeeId FROM auth.AppUser WHERE UserId=@ActorUserId), @At DATETIME2(3)=SYSUTCDATETIME();
        IF @Employee IS NULL THROW 50403, 'Linked employee required.', 1;
        EXEC auth.usp_Access_Require @ActorUserId,'Attendance.Punch',@Employee;
        DECLARE @D DATE=(SELECT WorkDate FROM att.ufn_WorkDate(@Employee,@At,@Direction));
        EXEC att.usp_Period_Guard @D;
        IF NOT EXISTS (SELECT 1 FROM att.ufn_Schedule(@Employee,@D) WHERE ShiftId IS NOT NULL)
            THROW 50409, 'No shift assigned.', 1;
        IF @Direction NOT IN ('IN','OUT') OR @Direction=ISNULL((SELECT TOP(1) Direction FROM att.AttendancePunch
            WHERE EmployeeId=@Employee AND WorkDate=@D ORDER BY AtUtc DESC,AttendancePunchId DESC),'OUT')
            OR EXISTS (SELECT 1 FROM att.RegularizationRequest WHERE EmployeeId=@Employee AND WorkDate=@D AND Status='Approved')
            THROW 50409, 'Punch order or correction conflict.', 1;
        INSERT att.AttendancePunch(EmployeeId,WorkDate,AtUtc,Direction,Source,CreatedBy)
        VALUES(@Employee,@D,@At,@Direction,'Web',@ActorUserId);
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,@Direction,'att.AttendancePunch',SCOPE_IDENTITY());
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE att.usp_Punch_Import
    @ActorUserId INT, @Rows NVARCHAR(MAX), @Commit BIT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC att.usp_Period_Guard;
        EXEC auth.usp_Access_Require @ActorUserId,'Attendance.Manage';
        IF ISJSON(@Rows,ARRAY)<>1 OR (SELECT COUNT(*) FROM OPENJSON(@Rows)) NOT BETWEEN 1 AND 100
            THROW 50409, 'Expected one to 100 punches.', 1;
        SELECT j.LineNumber,e.EmployeeId,w.WorkDate,j.AtUtc,j.Direction,j.DeviceId,
            CASE WHEN e.EmployeeId IS NULL THEN 'Unknown employee'
                WHEN j.AtUtc IS NULL OR j.AtUtc>SYSUTCDATETIME() OR j.Direction NOT IN ('IN','OUT') THEN 'Invalid punch'
                WHEN NOT EXISTS(SELECT 1 FROM att.ufn_Schedule(e.EmployeeId,w.WorkDate) WHERE ShiftId IS NOT NULL) THEN 'No shift'
                WHEN EXISTS(SELECT 1 FROM att.PeriodLock WHERE IsLocked=1 AND w.WorkDate BETWEEN MonthStart AND EOMONTH(MonthStart)) THEN 'Locked'
                WHEN EXISTS(SELECT 1 FROM att.AttendancePunch WHERE EmployeeId=e.EmployeeId AND AtUtc=j.AtUtc AND Direction=j.Direction)
                    OR ROW_NUMBER() OVER(PARTITION BY e.EmployeeId,j.AtUtc,j.Direction ORDER BY j.LineNumber)>1 THEN 'Duplicate'
                WHEN EXISTS(SELECT 1 FROM att.RegularizationRequest WHERE EmployeeId=e.EmployeeId AND WorkDate=w.WorkDate AND Status='Approved')
                    THEN 'Already corrected'
                WHEN EXISTS(SELECT 1 FROM att.AttendancePunch WHERE EmployeeId=e.EmployeeId AND WorkDate=w.WorkDate AND Source='Web')
                    THEN 'Review sources' ELSE 'Ready' END AS Outcome
        INTO #Incoming
        FROM OPENJSON(@Rows) WITH(LineNumber INT,EmployeeCode NVARCHAR(20),AtUtc DATETIME2(3),Direction VARCHAR(3),DeviceId NVARCHAR(60)) j
        LEFT JOIN hr.Employee e ON e.EmployeeCode=j.EmployeeCode AND e.IsDeleted=0
        CROSS APPLY att.ufn_WorkDate(e.EmployeeId,j.AtUtc,j.Direction) w;
        IF @Commit=1 AND NOT EXISTS(SELECT 1 FROM #Incoming WHERE Outcome NOT IN ('Ready','Duplicate','Review sources'))
        BEGIN
            DECLARE @Added TABLE(Id INT);
            INSERT att.AttendancePunch(EmployeeId,WorkDate,AtUtc,Direction,Source,DeviceId,CreatedBy)
            OUTPUT inserted.AttendancePunchId INTO @Added
            SELECT EmployeeId,WorkDate,AtUtc,Direction,'Device',DeviceId,@ActorUserId FROM #Incoming WHERE Outcome<>'Duplicate';
            INSERT audit.AuditLog(UserId,Action,EntityName,EntityId)
            SELECT @ActorUserId,'Import','att.AttendancePunch',Id FROM @Added;
            UPDATE #Incoming SET Outcome=CASE Outcome WHEN 'Ready' THEN 'Imported' ELSE 'Imported for review' END
                WHERE Outcome<>'Duplicate';
        END;
        SELECT LineNumber,Outcome FROM #Incoming ORDER BY LineNumber;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE att.usp_Day_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Attendance.Read', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    IF @Month IS NULL OR DAY(@Month)<>1 THROW 50409, 'Month required.', 1;
    
    SELECT e.EmployeeId, e.EmployeeCode, d.WorkDate, f.ShiftName, f.InUtc, f.OutUtc, f.WorkedMinutes, f.LeaveDays, f.Status, f.IsLocked, ROW_NUMBER() OVER (ORDER BY d.WorkDate DESC,e.EmployeeCode) AS Seq
    INTO #Rows
    FROM hr.ufn_EmployeeScope(@ActorUserId,'Attendance.Read') s JOIN hr.Employee e ON s.EmployeeId=e.EmployeeId
    CROSS JOIN att.ufn_Dates(@Month,EOMONTH(@Month)) d
    OUTER APPLY (SELECT a.ShiftName,a.InUtc,a.OutUtc,a.WorkedMinutes,a.LeaveDays,a.Status,CONVERT(BIT,1) IsLocked
        FROM att.AttendanceDay a JOIN att.PeriodLock p ON p.PeriodLockId=a.PeriodLockId
        WHERE p.IsLocked=1 AND a.WorkDate=d.WorkDate AND a.EmployeeId=e.EmployeeId
        UNION ALL
        SELECT v.ShiftName,v.InUtc,v.OutUtc,v.WorkedMinutes,v.LeaveDays,v.Status,CONVERT(BIT,0)
        FROM att.ufn_Day(e.EmployeeId,d.WorkDate) v
        WHERE NOT EXISTS(SELECT 1 FROM att.PeriodLock WHERE MonthStart=@Month AND IsLocked=1)) f
    WHERE f.Status IS NOT NULL
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode+' '+f.Status)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT EmployeeId, EmployeeCode, WorkDate, ShiftName, InUtc, OutUtc, WorkedMinutes, LeaveDays, Status, IsLocked
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE att.usp_Punch_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Attendance.Read', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    IF @Month IS NULL OR DAY(@Month)<>1 THROW 50409, 'Month required.', 1;
    
    SELECT p.AttendancePunchId AS Id, e.EmployeeCode, p.WorkDate, p.AtUtc, p.Direction, p.Source, p.DeviceId, ROW_NUMBER() OVER (ORDER BY p.AtUtc DESC,p.AttendancePunchId) AS Seq
    INTO #Rows
    FROM hr.ufn_EmployeeScope(@ActorUserId,'Attendance.Read') s JOIN hr.Employee e ON e.EmployeeId=s.EmployeeId
    JOIN att.AttendancePunch p ON p.EmployeeId=e.EmployeeId WHERE p.WorkDate BETWEEN @Month AND EOMONTH(@Month)
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, EmployeeCode, WorkDate, AtUtc, Direction, Source, DeviceId
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
