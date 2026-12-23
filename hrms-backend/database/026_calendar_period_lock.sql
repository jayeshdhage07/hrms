SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE lv.usp_Calendar_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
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
    WHERE 1=1
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode+' '+e.FirstName+' '+e.LastName)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT EmployeeId, EmployeeCode, FirstName, LastName, WorkDate, IsHoliday, IsOff, Morning, Afternoon
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE att.usp_Period_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Attendance.Manage';
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    
    
    SELECT p.PeriodLockId AS Id, p.MonthStart, p.IsLocked, p.PayrollUsed, p.UnlockReason, p.RowVer, ROW_NUMBER() OVER (ORDER BY p.MonthStart DESC,p.PeriodLockId DESC) AS Seq
    INTO #Rows
    FROM att.PeriodLock p WHERE 1=1
     AND (@Search IS NULL OR CHARINDEX(@Search,CONVERT(VARCHAR(10),p.MonthStart,23))>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, MonthStart, IsLocked, PayrollUsed, UnlockReason, RowVer
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE att.usp_Period_Lock
    @ActorUserId INT, @Month DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC att.usp_Period_Guard @Month;
        EXEC auth.usp_Access_Require @ActorUserId,'Attendance.Manage';
        IF DAY(@Month)<>1 OR EOMONTH(@Month)>=CONVERT(DATE,DATEADD(MINUTE,330,SYSUTCDATETIME()))
            THROW 50409, 'Complete month required.', 1;
        IF EXISTS (SELECT 1 FROM att.RegularizationRequest WHERE Status='Pending' AND WorkDate BETWEEN @Month AND EOMONTH(@Month))
            OR EXISTS(SELECT 1 FROM lv.LeaveRequest WHERE Status='Pending' AND FromDate<=EOMONTH(@Month) AND ToDate>=@Month)
            THROW 50409, 'Resolve pending approvals first.', 1;
        INSERT att.PeriodLock(MonthStart,IsLocked,PayrollUsed,CreatedBy) VALUES(@Month,1,0,@ActorUserId);
        DECLARE @Id INT=SCOPE_IDENTITY();
        SELECT a.EmployeeId,d.WorkDate,a.LocationId,a.ShiftId,a.ShiftName,a.StartTime,a.EndTime,a.IsOff,a.IsHoliday,
            a.InUtc,a.OutUtc,a.WorkedMinutes,a.LeaveDays,a.Status INTO #Month
        FROM hr.Employee e WITH(HOLDLOCK) CROSS JOIN att.ufn_Dates(@Month,EOMONTH(@Month)) d
        CROSS APPLY att.ufn_Day(e.EmployeeId,d.WorkDate) a;
        IF NOT EXISTS(SELECT 1 FROM #Month) OR EXISTS(SELECT 1 FROM #Month WHERE Status IN
            ('Missing punch','Source conflict','Leave conflict','Unconfigured','Scheduled'))
            THROW 50409, 'Resolve attendance exceptions first.', 1;
        INSERT att.AttendanceDay(EmployeeId,WorkDate,LocationId,ShiftId,ShiftName,StartTime,EndTime,IsOff,IsHoliday,
            InUtc,OutUtc,WorkedMinutes,LeaveDays,Status,PeriodLockId,CreatedBy)
        SELECT EmployeeId,WorkDate,LocationId,ShiftId,ShiftName,StartTime,EndTime,IsOff,IsHoliday,
            InUtc,OutUtc,WorkedMinutes,LeaveDays,Status,@Id,@ActorUserId FROM #Month;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId)
        SELECT @ActorUserId,'Snapshot','att.AttendanceDay',AttendanceDayId FROM att.AttendanceDay WHERE PeriodLockId=@Id;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Lock','att.PeriodLock',@Id);
        SELECT PeriodLockId,RowVer FROM att.PeriodLock WHERE PeriodLockId=@Id;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE att.usp_Period_Unlock
    @ActorUserId INT, @Id INT,@RowVer BINARY(8),@Reason NVARCHAR(300)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC att.usp_Period_Guard;
        EXEC auth.usp_Access_Require @ActorUserId,'Attendance.Manage';
        IF NULLIF(TRIM(@Reason),'') IS NULL THROW 50409, 'Reason required.', 1;
        UPDATE att.PeriodLock SET IsLocked=0,UnlockReason=@Reason,ModifiedAtUtc=SYSUTCDATETIME(),ModifiedBy=@ActorUserId
        WHERE PeriodLockId=@Id AND IsLocked=1 AND PayrollUsed=0 AND RowVer=@RowVer;
        IF @@ROWCOUNT<>1 THROW 50409, 'Cannot unlock after payroll use or stale change.', 1;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Unlock','att.PeriodLock',@Id);
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
-- Future payroll must call in its own transaction. Rollback also releases the claim.
CREATE OR ALTER PROCEDURE att.usp_Period_Claim
    @ActorUserId INT,@Month DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC att.usp_Period_Guard;
    EXEC auth.usp_Access_Require @ActorUserId,'Payroll.Prepare';
    DECLARE @Id INT;
    SELECT @Id=PeriodLockId FROM att.PeriodLock WITH(UPDLOCK,HOLDLOCK) WHERE MonthStart=@Month AND IsLocked=1;
    IF @Id IS NULL THROW 50409, 'Lock required before payroll.', 1;
    UPDATE att.PeriodLock SET PayrollUsed=1,ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME() WHERE PeriodLockId=@Id AND PayrollUsed=0;
    IF @@ROWCOUNT=1 INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Claim','att.PeriodLock',@Id);
    SELECT @Id AS PeriodLockId;
END;
GO
