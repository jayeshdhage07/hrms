SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE hr.usp_Report_Page
    @ActorUserId INT,@Kind VARCHAR(15),@FromDate DATE,@ToDate DATE,@PageNumber INT=1,@PageSize INT=20,
    @Search NVARCHAR(100)=NULL,@Export BIT=0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @Permission NVARCHAR(100)=CASE @Kind WHEN 'headcount' THEN 'Report.Workforce' WHEN 'attrition' THEN 'Report.Workforce'
        WHEN 'attendance' THEN 'Report.Time' WHEN 'payroll' THEN 'Report.Payroll' END;
    IF @Permission IS NULL OR @FromDate>@ToDate OR @FromDate IS NULL OR @ToDate IS NULL
        OR @PageNumber<1 OR @PageSize NOT BETWEEN 1 AND 100 OR DATEDIFF(DAY,@FromDate,@ToDate)>365
        THROW 50409,'Invalid report range.',1;
    EXEC auth.usp_Access_Require @ActorUserId,@Permission,@List=1;
    IF @Export=1 EXEC auth.usp_Access_Require @ActorUserId,'Report.Export';
    SELECT e.EmployeeId,e.EmployeeCode,e.DateOfJoining,e.DateOfExit INTO #People
    FROM hr.Employee e JOIN hr.ufn_EmployeeScope(@ActorUserId,@Permission) g ON e.EmployeeId=g.EmployeeId
    WHERE @Export=0 OR EXISTS(SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId,'Report.Export') x WHERE x.EmployeeId=e.EmployeeId);
    CREATE UNIQUE CLUSTERED INDEX IX_People ON #People(EmployeeId);
    CREATE TABLE #Report(
        Label NVARCHAR(250) NOT NULL,Department NVARCHAR(150) NULL,AsOf DATE NOT NULL,
        Opening INT NULL,Joined INT NULL,Departed INT NULL,Closing INT NULL,Attrition DECIMAL(18,2) NULL,
        Status NVARCHAR(50) NULL,MinutesWorked INT NULL,LeaveDays DECIMAL(4,2) NULL,
        Gross DECIMAL(18,2) NULL,Tds DECIMAL(18,2) NULL,Net DECIMAL(18,2) NULL
    );
    IF @Kind IN ('headcount','attrition')
    BEGIN
        -- Opening is immediately before the period. Closing is after exits on its final date.
        INSERT #Report(Label,Department,AsOf,Opening,Joined,Departed,Closing,Attrition)
        SELECT l.Name,d.Name,@ToDate,SUM(a.Opening),SUM(a.Joined),SUM(a.Departed),SUM(a.Closing),
            CONVERT(DECIMAL(18,2),200.0*SUM(a.Departed)/NULLIF(SUM(a.Opening)+SUM(a.Closing),0))
        FROM #People p
        CROSS APPLY (VALUES
            (DATEADD(DAY,-1,@FromDate), IIF(p.DateOfJoining<@FromDate AND ISNULL(p.DateOfExit,'99991231')>=@FromDate,1,0),0,0,0),
            (p.DateOfJoining,0,IIF(p.DateOfJoining BETWEEN @FromDate AND @ToDate,1,0),0,0),
            (p.DateOfExit,0,0,IIF(p.DateOfExit BETWEEN @FromDate AND @ToDate,1,0),0),
            (@ToDate,0,0,0,IIF(p.DateOfJoining<=@ToDate AND ISNULL(p.DateOfExit,'99991231')>@ToDate,1,0))
        ) a(OnDate,Opening,Joined,Departed,Closing)
        CROSS APPLY (SELECT TOP(1) LocationId,DepartmentId FROM hr.EmploymentHistory
            WHERE EmployeeId=p.EmployeeId AND EffectiveFrom<=a.OnDate ORDER BY EffectiveFrom DESC,EmploymentHistoryId DESC) h
        JOIN org.Location l ON l.LocationId=h.LocationId JOIN org.Department d ON d.DepartmentId=h.DepartmentId
        WHERE a.Opening+a.Joined+a.Departed+a.Closing>0 AND (@Search IS NULL OR CHARINDEX(@Search,l.Name+' '+d.Name)>0)
        GROUP BY l.LocationId,d.DepartmentId,l.Name,d.Name;
    END
    ELSE IF @Kind='attendance'
    BEGIN
        INSERT #Report(Label,Department,AsOf,Status,MinutesWorked,LeaveDays)
        SELECT p.EmployeeCode,l.Name,a.WorkDate,a.Status,a.WorkedMinutes,a.LeaveDays
        FROM #People p JOIN att.AttendanceDay a ON p.EmployeeId=a.EmployeeId
        JOIN att.PeriodLock k ON a.PeriodLockId=k.PeriodLockId AND k.IsLocked=1
        JOIN org.Location l ON l.LocationId=a.LocationId
        WHERE a.WorkDate BETWEEN @FromDate AND @ToDate AND (@Search IS NULL OR CHARINDEX(@Search,p.EmployeeCode+' '+l.Name+' '+a.Status)>0)
        UNION ALL
        SELECT p.EmployeeCode,l.Name,d.WorkDate,a.Status,a.WorkedMinutes,a.LeaveDays
        FROM #People p CROSS JOIN att.ufn_Dates(@FromDate,@ToDate) d
        CROSS APPLY att.ufn_Day(p.EmployeeId,d.WorkDate) a LEFT JOIN org.Location l ON l.LocationId=a.LocationId
        WHERE NOT EXISTS(SELECT 1 FROM att.PeriodLock k WHERE k.IsLocked=1 AND d.WorkDate BETWEEN k.MonthStart AND EOMONTH(k.MonthStart))
        AND (@Search IS NULL OR CHARINDEX(@Search,CONCAT(p.EmployeeCode,' ',l.Name,' ',a.Status))>0);
    END
    ELSE
        INSERT #Report(Label,Department,AsOf,Gross,Tds,Net)
        SELECT JSON_VALUE(z.Inputs,'$.EmployeeCode'),CONCAT('Run #',r.PayrollRunId),r.PaymentDate,z.Gross,z.Tds,z.Net
        FROM #People p JOIN pay.PayrollRunEmployee z ON z.EmployeeId=p.EmployeeId
        JOIN pay.PayrollRun r ON z.PayrollRunId=r.PayrollRunId AND z.Revision=r.Revision
        WHERE r.State='Locked' AND r.PaymentDate BETWEEN @FromDate AND @ToDate
        AND (@Search IS NULL OR CHARINDEX(@Search,JSON_VALUE(z.Inputs,'$.EmployeeCode'))>0);
    INSERT audit.AuditLog(UserId,Action,EntityName) VALUES(@ActorUserId,IIF(@Export=1,'Export','Read'),CONCAT('Report.',@Kind));
    SELECT COUNT(*) FROM #Report;
    SELECT Label,Department,AsOf,Opening,Joined,Departed,Closing,Attrition,Status,MinutesWorked,LeaveDays,Gross,Tds,Net
    FROM #Report ORDER BY AsOf DESC,Label,Department
    OFFSET (IIF(@Export=1,0,CONVERT(BIGINT,@PageNumber)-1)*@PageSize) ROWS
    FETCH NEXT (IIF(@Export=1,2147483647,@PageSize)) ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE audit.usp_Event_Page
    @ActorUserId INT,@PageNumber INT=1,@PageSize INT=20,@FromDate DATE=NULL,@ToDate DATE=NULL,
    @Search NVARCHAR(100)=NULL,@UserId INT=NULL,@Id BIGINT=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId,'Audit.Read';
    IF @PageNumber<1 OR @PageSize NOT BETWEEN 1 AND 100 OR @FromDate>@ToDate THROW 50409,'Invalid page.',1;
    SELECT AuditLogId AS Id,OccurredAtUtc,UserId,Action,EntityName,TRY_CONVERT(BIGINT,EntityId) EntityId
    INTO #Events FROM audit.AuditLog
    WHERE (@Id IS NULL OR AuditLogId=@Id) AND (@UserId IS NULL OR UserId=@UserId)
        AND (@FromDate IS NULL OR OccurredAtUtc>=DATEADD(MINUTE,-330,CONVERT(DATETIME2,@FromDate)))
        AND (@ToDate IS NULL OR OccurredAtUtc<DATEADD(MINUTE,1110,CONVERT(DATETIME2,@ToDate)))
        AND (@Search IS NULL OR CHARINDEX(@Search,CONCAT(Action,' ',EntityName,' ',TRY_CONVERT(BIGINT,EntityId)))>0);
    SELECT COUNT(*) FROM #Events;
    SELECT Id,OccurredAtUtc,UserId,Action,EntityName,EntityId FROM #Events ORDER BY Id DESC
        OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
