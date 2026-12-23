SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE lv.usp_Request_Apply
    @ActorUserId INT, @LeaveTypeId INT,@FromDate DATE,@ToDate DATE,@Portion VARCHAR(4),@Reason NVARCHAR(300)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC att.usp_Period_Guard @FromDate,@ToDate;
        DECLARE @Employee INT=(SELECT EmployeeId FROM auth.AppUser WHERE UserId=@ActorUserId);
        IF @Employee IS NULL THROW 50403, 'Linked employee required.', 1;
        EXEC auth.usp_Access_Require @ActorUserId,'Leave.Apply',@Employee;
        DECLARE @Policy INT,@Min DECIMAL(9,2),@Max DECIMAL(9,2),@Sandwich BIT,@Half BIT,@Eligible DATE,@Location INT;
        SELECT @Policy=p.LeavePolicyId,@Min=p.MinDays,@Max=p.MaxDays,@Sandwich=p.Sandwich,@Half=p.AllowHalf,
            @Eligible=DATEADD(DAY,p.EligibilityDays,e.DateOfJoining),@Location=p.LocationId
        FROM att.ufn_Schedule(@Employee,@FromDate) s JOIN hr.Employee e ON e.EmployeeId=s.EmployeeId
        JOIN lv.LeavePolicy p ON p.LocationId=s.LocationId AND p.LeaveTypeId=@LeaveTypeId
        JOIN lv.LeaveType t ON t.LeaveTypeId=p.LeaveTypeId AND t.IsActive=1
        WHERE p.EffectiveFrom<=@FromDate AND (p.EffectiveTo IS NULL OR p.EffectiveTo>=@ToDate);
        IF @Policy IS NULL OR @FromDate<@Eligible OR @ToDate<@FromDate OR @Portion NOT IN ('Full','AM','PM')
            OR (@Portion<>'Full' AND (@Half=0 OR @FromDate<>@ToDate))
            THROW 50409, 'Policy, eligibility, date or half day conflict.', 1;
        DECLARE @Slots TINYINT=CASE @Portion WHEN 'AM' THEN 1 WHEN 'PM' THEN 2 ELSE 3 END;
        SELECT d.WorkDate,s.LocationId,s.IsOff,s.IsHoliday INTO #Range FROM att.ufn_Dates(@FromDate,@ToDate) d
        OUTER APPLY att.ufn_Schedule(@Employee,d.WorkDate) s;
        IF EXISTS(SELECT 1 FROM #Range WHERE IsOff IS NULL OR LocationId<>@Location OR LocationId IS NULL)
            THROW 50409, 'Missing schedule or location changed. Split at the transfer.', 1;
        -- Only charge intervening non-working days between two working dates.
        DECLARE @First DATE,@Last DATE;
        SELECT @First=MIN(WorkDate),@Last=MAX(WorkDate) FROM #Range WHERE IsOff=0 AND IsHoliday=0;
        SELECT WorkDate,CONVERT(DECIMAL(4,2),IIF(@Slots=3,1.0,0.5)) Units INTO #Charge
        FROM #Range WHERE (IsOff=0 AND IsHoliday=0) OR (@Sandwich=1 AND WorkDate BETWEEN @First AND @Last);
        DECLARE @Units DECIMAL(9,2)=(SELECT SUM(Units) FROM #Charge);
        IF @Units IS NULL OR @Units NOT BETWEEN @Min AND @Max THROW 50409, 'Duration outside policy.', 1;
        IF EXISTS (SELECT 1 FROM lv.LeaveRequest q JOIN lv.LeaveDay d ON q.LeaveRequestId=d.LeaveRequestId
            JOIN #Charge c ON c.WorkDate=d.WorkDate WHERE q.EmployeeId=@Employee AND q.Status IN ('Pending','Approved')
            AND d.Slots & @Slots<>0) THROW 50409, 'Requested session is taken.', 1;
        INSERT lv.LeaveRequest(EmployeeId,LeavePolicyId,FromDate,ToDate,Portion,Units,Reason,Status,CreatedBy)
        VALUES(@Employee,@Policy,@FromDate,@ToDate,@Portion,@Units,@Reason,'Pending',@ActorUserId);
        DECLARE @Id INT=SCOPE_IDENTITY();
        INSERT lv.LeaveDay(LeaveRequestId,WorkDate,Slots,Units,CreatedBy)
        SELECT @Id,WorkDate,@Slots,Units,@ActorUserId FROM #Charge;
        IF EXISTS(SELECT 1 FROM lv.ufn_BalanceViolation(@Employee,@LeaveTypeId,@FromDate))
            THROW 50409, 'Insufficient balance.', 1;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Apply','lv.LeaveRequest',@Id);
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) SELECT @ActorUserId,'Reserve','lv.LeaveDay',LeaveDayId
        FROM lv.LeaveDay WHERE LeaveRequestId=@Id;
        SELECT LeaveRequestId,RowVer FROM lv.LeaveRequest WHERE LeaveRequestId=@Id;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE lv.usp_Request_Decide
    @ActorUserId INT, @Id INT,@RowVer BINARY(8),@Action VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC att.usp_Period_Guard;
        DECLARE @Employee INT,@From DATE,@To DATE,@Type INT,@Policy INT,@State VARCHAR(10);
        SELECT @Employee=q.EmployeeId,@From=q.FromDate,@To=q.ToDate,@Type=p.LeaveTypeId,@Policy=q.LeavePolicyId,@State=q.Status
        FROM lv.LeaveRequest q WITH(UPDLOCK,HOLDLOCK) JOIN lv.LeavePolicy p ON p.LeavePolicyId=q.LeavePolicyId
        WHERE q.LeaveRequestId=@Id AND q.RowVer=@RowVer;
        IF @Employee IS NULL THROW 50409, 'Request changed.', 1;
        IF @Action='Cancelled'
        BEGIN
            EXEC auth.usp_Access_Require @ActorUserId,'Leave.Apply',@Employee;
            IF NOT EXISTS(SELECT 1 FROM auth.AppUser WHERE UserId=@ActorUserId AND EmployeeId=@Employee)
                THROW 50403, 'Only owner may cancel.', 1;
        END
        ELSE
        BEGIN
            EXEC auth.usp_Access_Require @ActorUserId,'Leave.Approve',@Employee;
            IF EXISTS(SELECT 1 FROM auth.AppUser WHERE UserId=@ActorUserId AND EmployeeId=@Employee)
                THROW 50403, 'Cannot approve own request.', 1;
        END;
        EXEC att.usp_Period_Guard @From,@To;
        IF @Action NOT IN ('Cancelled','Approved','Rejected') OR (@State<>'Pending' AND NOT (@State='Approved' AND @Action='Cancelled'))
            THROW 50409, 'Invalid transition.', 1;
        UPDATE lv.LeaveRequest SET Status=@Action,DecidedBy=@ActorUserId,DecidedAtUtc=SYSUTCDATETIME(),
            ModifiedAtUtc=SYSUTCDATETIME(),ModifiedBy=@ActorUserId WHERE LeaveRequestId=@Id;
        IF @Action='Approved' OR @State='Approved'
        BEGIN
            DECLARE @Posted TABLE(Id INT);
            INSERT lv.LeaveLedger(EmployeeId,LeaveTypeId,LeavePolicyId,EntryDate,Kind,Amount,LeaveRequestId,CreatedBy)
            OUTPUT inserted.LeaveLedgerId INTO @Posted
            SELECT @Employee,@Type,@Policy,WorkDate,IIF(@Action='Approved','Use','Reversal'),
                IIF(@Action='Approved',-Units,Units),@Id,@ActorUserId FROM lv.LeaveDay WHERE LeaveRequestId=@Id;
            INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) SELECT @ActorUserId,@Action,'lv.LeaveLedger',Id FROM @Posted;
        END;
        IF EXISTS(SELECT 1 FROM lv.ufn_BalanceViolation(@Employee,@Type,@From)) THROW 50409, 'Insufficient balance.', 1;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,@Action,'lv.LeaveRequest',@Id);
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE lv.usp_Request_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Leave.Read', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    
    
    SELECT q.LeaveRequestId AS Id, e.EmployeeId, e.EmployeeCode, t.Name, q.FromDate, q.ToDate, q.Portion, q.Units, q.Status, q.Reason, q.RowVer, ROW_NUMBER() OVER (ORDER BY q.CreatedAtUtc DESC,q.LeaveRequestId) AS Seq
    INTO #Rows
    FROM hr.ufn_EmployeeScope(@ActorUserId,'Leave.Read') s JOIN hr.Employee e ON e.EmployeeId=s.EmployeeId
    JOIN lv.LeaveRequest q ON q.EmployeeId=e.EmployeeId
    JOIN lv.LeavePolicy p ON p.LeavePolicyId=q.LeavePolicyId JOIN lv.LeaveType t ON t.LeaveTypeId=p.LeaveTypeId
    WHERE 1=1
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode+' '+q.Status)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, EmployeeId, EmployeeCode, Name, FromDate, ToDate, Portion, Units, Status, Reason, RowVer
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE lv.usp_Request_Inbox
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Leave.Approve', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    
    
    SELECT q.LeaveRequestId AS Id, e.EmployeeId, e.EmployeeCode, t.Name, q.FromDate, q.ToDate, q.Portion, q.Units, q.Status, q.Reason, q.RowVer, ROW_NUMBER() OVER (ORDER BY q.CreatedAtUtc DESC,q.LeaveRequestId) AS Seq
    INTO #Rows
    FROM hr.ufn_EmployeeScope(@ActorUserId,'Leave.Approve') s JOIN hr.Employee e ON e.EmployeeId=s.EmployeeId
    JOIN lv.LeaveRequest q ON q.EmployeeId=e.EmployeeId
    JOIN lv.LeavePolicy p ON p.LeavePolicyId=q.LeavePolicyId JOIN lv.LeaveType t ON t.LeaveTypeId=p.LeaveTypeId
    WHERE q.Status='Pending' AND NOT EXISTS (SELECT 1 FROM auth.AppUser WHERE UserId=@ActorUserId AND EmployeeId=e.EmployeeId)
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode+' '+q.Status)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, EmployeeId, EmployeeCode, Name, FromDate, ToDate, Portion, Units, Status, Reason, RowVer
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
