SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE att.usp_Regularization_Request
    @ActorUserId INT, @WorkDate DATE,@InUtc DATETIME2(3),@OutUtc DATETIME2(3),@Reason NVARCHAR(300)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC att.usp_Period_Guard @WorkDate;
        DECLARE @Employee INT=(SELECT EmployeeId FROM auth.AppUser WHERE UserId=@ActorUserId);
        IF @Employee IS NULL THROW 50403, 'Linked employee required.', 1;
        EXEC auth.usp_Access_Require @ActorUserId,'Attendance.Request',@Employee;
        IF @InUtc>=@OutUtc OR @OutUtc>SYSUTCDATETIME() OR DATEDIFF(MINUTE,@InUtc,@OutUtc)>1440
            OR @WorkDate<>CONVERT(DATE,DATEADD(MINUTE,330,@InUtc))
            OR NOT EXISTS (SELECT 1 FROM att.ufn_Schedule(@Employee,@WorkDate) WHERE ShiftId IS NOT NULL
                AND (EndsNextDay=1 OR @WorkDate=CONVERT(DATE,DATEADD(MINUTE,330,@OutUtc))))
            OR EXISTS(SELECT 1 FROM att.RegularizationRequest WHERE EmployeeId=@Employee AND WorkDate=@WorkDate AND Status='Pending')
            THROW 50409, 'Invalid workday or duplicate request.', 1;
        INSERT att.RegularizationRequest(EmployeeId,WorkDate,InUtc,OutUtc,Reason,Status,CreatedBy)
        VALUES(@Employee,@WorkDate,@InUtc,@OutUtc,@Reason,'Pending',@ActorUserId);
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Request','att.RegularizationRequest',SCOPE_IDENTITY());
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE att.usp_Regularization_Decide
    @ActorUserId INT, @Id INT,@RowVer BINARY(8),@Action VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC att.usp_Period_Guard;
        DECLARE @Employee INT,@D DATE;
        SELECT @Employee=EmployeeId,@D=WorkDate FROM att.RegularizationRequest WITH(UPDLOCK,HOLDLOCK)
        WHERE RegularizationRequestId=@Id AND Status='Pending' AND RowVer=@RowVer;
        IF @Employee IS NULL THROW 50409, 'Request changed.', 1;
        EXEC auth.usp_Access_Require @ActorUserId,'Attendance.Approve',@Employee;
        IF EXISTS(SELECT 1 FROM auth.AppUser WHERE UserId=@ActorUserId AND EmployeeId=@Employee)
            THROW 50403, 'Cannot approve own request.', 1;
        EXEC att.usp_Period_Guard @D;
        IF @Action NOT IN ('Approved','Rejected') THROW 50409, 'Invalid decision.', 1;
        UPDATE att.RegularizationRequest SET Status=@Action,DecidedBy=@ActorUserId,DecidedAtUtc=SYSUTCDATETIME(),
            ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME() WHERE RegularizationRequestId=@Id;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,@Action,'att.RegularizationRequest',@Id);
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE att.usp_Regularization_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Attendance.Read', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    
    
    SELECT q.RegularizationRequestId AS Id, e.EmployeeId, e.EmployeeCode, q.WorkDate, q.InUtc, q.OutUtc, q.Status, q.Reason, q.RowVer, ROW_NUMBER() OVER (ORDER BY q.CreatedAtUtc DESC,q.RegularizationRequestId) AS Seq
    INTO #Rows
    FROM hr.ufn_EmployeeScope(@ActorUserId,'Attendance.Read') s JOIN hr.Employee e ON e.EmployeeId=s.EmployeeId
    JOIN att.RegularizationRequest q ON q.EmployeeId=e.EmployeeId
    
    WHERE 1=1
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode+' '+q.Status)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, EmployeeId, EmployeeCode, WorkDate, InUtc, OutUtc, Status, Reason, RowVer
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE att.usp_Regularization_Inbox
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Attendance.Approve', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    
    
    SELECT q.RegularizationRequestId AS Id, e.EmployeeId, e.EmployeeCode, q.WorkDate, q.InUtc, q.OutUtc, q.Status, q.Reason, q.RowVer, ROW_NUMBER() OVER (ORDER BY q.CreatedAtUtc DESC,q.RegularizationRequestId) AS Seq
    INTO #Rows
    FROM hr.ufn_EmployeeScope(@ActorUserId,'Attendance.Approve') s JOIN hr.Employee e ON e.EmployeeId=s.EmployeeId
    JOIN att.RegularizationRequest q ON q.EmployeeId=e.EmployeeId
    
    WHERE q.Status='Pending' AND NOT EXISTS (SELECT 1 FROM auth.AppUser WHERE UserId=@ActorUserId AND EmployeeId=e.EmployeeId)
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode+' '+q.Status)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, EmployeeId, EmployeeCode, WorkDate, InUtc, OutUtc, Status, Reason, RowVer
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
