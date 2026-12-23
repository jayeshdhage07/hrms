SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE lv.usp_Type_Save
    @ActorUserId INT, @Code NVARCHAR(20),@Name NVARCHAR(100),@IsPaid BIT,@IsActive BIT,@Id INT=NULL,@RowVer BINARY(8)=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC att.usp_Period_Guard;
        EXEC auth.usp_Access_Require @ActorUserId,'Leave.Manage';
        IF @Id IS NULL
        BEGIN
            INSERT lv.LeaveType(Code,Name,IsPaid,IsActive,CreatedBy) VALUES(@Code,@Name,@IsPaid,@IsActive,@ActorUserId);
            SET @Id=SCOPE_IDENTITY();
        END
        ELSE
        BEGIN
            UPDATE lv.LeaveType SET Name=@Name,IsActive=@IsActive,ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME()
                WHERE LeaveTypeId=@Id AND RowVer=@RowVer AND IsPaid=@IsPaid AND Code=@Code;
            IF @@ROWCOUNT<>1 THROW 50409, 'Stale or immutable leave type.', 1;
        END;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Save','lv.LeaveType',@Id);
        SELECT LeaveTypeId,RowVer FROM lv.LeaveType WHERE LeaveTypeId=@Id;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE lv.usp_Policy_Create
    @ActorUserId INT, @LeaveTypeId INT,@LocationId INT,@EffectiveFrom DATE,@EffectiveTo DATE,
    @YearStartMonth INT,@Frequency VARCHAR(10),@AnnualDays DECIMAL(9,2),@Prorate BIT,@EligibilityDays INT,
    @CarryLimit DECIMAL(9,2),@AllowHalf BIT,@Sandwich BIT,@NegativeLimit DECIMAL(9,2),@MinDays DECIMAL(9,2),@MaxDays DECIMAL(9,2)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC att.usp_Period_Guard @EffectiveFrom,@EffectiveTo;
        EXEC auth.usp_Access_Require @ActorUserId,'Leave.Manage';
        IF EXISTS(SELECT 1 FROM att.PeriodLock WHERE IsLocked=1 AND MonthStart<=ISNULL(@EffectiveTo,'99991231') AND EOMONTH(MonthStart)>=@EffectiveFrom)
            THROW 50409, 'Policy affects a closed period.', 1;
        IF NOT EXISTS (SELECT 1 FROM org.Location WHERE LocationId=@LocationId AND IsActive=1)
            OR NOT EXISTS(SELECT 1 FROM lv.LeaveType WHERE LeaveTypeId=@LeaveTypeId AND IsActive=1)
            OR EXISTS(SELECT 1 FROM lv.LeavePolicy WHERE LocationId=@LocationId AND LeaveTypeId=@LeaveTypeId
                AND ISNULL(EffectiveTo,'99991231')>=@EffectiveFrom AND EffectiveFrom<=ISNULL(@EffectiveTo,'99991231'))
            THROW 50409, 'Policy collision or inactive master.', 1;
        INSERT lv.LeavePolicy(LeaveTypeId,LocationId,EffectiveFrom,EffectiveTo,YearStartMonth,Frequency,AnnualDays,
            Prorate,EligibilityDays,CarryLimit,AllowHalf,Sandwich,NegativeLimit,MinDays,MaxDays,CreatedBy)
        VALUES(@LeaveTypeId,@LocationId,@EffectiveFrom,@EffectiveTo,@YearStartMonth,@Frequency,@AnnualDays,
            @Prorate,@EligibilityDays,@CarryLimit,@AllowHalf,@Sandwich,@NegativeLimit,@MinDays,@MaxDays,@ActorUserId);
        DECLARE @Id INT=SCOPE_IDENTITY();
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Create','lv.LeavePolicy',@Id);
        SELECT LeavePolicyId,RowVer FROM lv.LeavePolicy WHERE LeavePolicyId=@Id;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE lv.usp_Policy_Close
    @ActorUserId INT, @Id INT,@RowVer BINARY(8),@EffectiveTo DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC att.usp_Period_Guard;
        EXEC auth.usp_Access_Require @ActorUserId,'Leave.Manage';
        DECLARE @Next DATE=DATEADD(DAY,1,@EffectiveTo);
        IF EXISTS(SELECT 1 FROM lv.LeaveRequest WHERE LeavePolicyId=@Id AND ToDate>@EffectiveTo AND Status IN ('Approved','Pending'))
            OR EXISTS(SELECT 1 FROM lv.LeaveLedger WHERE LeavePolicyId=@Id AND EntryDate>@EffectiveTo)
            OR EXISTS(SELECT 1 FROM att.PeriodLock WHERE IsLocked=1 AND EOMONTH(MonthStart)>=@Next)
            THROW 50409, 'Policy has later activity.', 1;
        UPDATE lv.LeavePolicy SET EffectiveTo=@EffectiveTo,ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME()
        WHERE LeavePolicyId=@Id AND RowVer=@RowVer AND (EffectiveTo IS NULL OR EffectiveTo>@EffectiveTo);
        IF @@ROWCOUNT<>1 THROW 50409, 'Policy changed.', 1;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Close','lv.LeavePolicy',@Id);
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
-- Include pending reservations and check future commitments after a backdated change.
CREATE OR ALTER FUNCTION lv.ufn_Available(@EmployeeId INT,@LeaveTypeId INT,@D DATE)
RETURNS TABLE AS RETURN (
    SELECT COALESCE(SUM(Amount),0) Available FROM (
        SELECT Amount FROM lv.LeaveLedger WHERE EmployeeId=@EmployeeId AND LeaveTypeId=@LeaveTypeId AND EntryDate<=@D
        UNION ALL
        SELECT -d.Units FROM lv.LeaveDay d JOIN lv.LeaveRequest r ON r.LeaveRequestId=d.LeaveRequestId
        JOIN lv.LeavePolicy p ON p.LeavePolicyId=r.LeavePolicyId
        WHERE r.EmployeeId=@EmployeeId AND p.LeaveTypeId=@LeaveTypeId AND r.Status='Pending' AND d.WorkDate<=@D
    ) movements
);
GO
CREATE OR ALTER FUNCTION lv.ufn_BalanceViolation(@EmployeeId INT,@Type INT,@From DATE)
RETURNS TABLE AS RETURN (
    SELECT d.WorkDate FROM lv.LeaveDay d
    JOIN lv.LeaveRequest q ON q.LeaveRequestId=d.LeaveRequestId
    JOIN lv.LeavePolicy p ON p.LeavePolicyId=q.LeavePolicyId
    CROSS APPLY lv.ufn_Available(@EmployeeId,@Type,d.WorkDate) b
    WHERE q.EmployeeId=@EmployeeId AND q.Status IN ('Pending','Approved') AND p.LeaveTypeId=@Type
        AND d.WorkDate>=@From AND b.Available < -p.NegativeLimit
);
GO
CREATE OR ALTER PROCEDURE lv.usp_Ledger_Adjust
    @ActorUserId INT, @EmployeeId INT,@LeaveTypeId INT,@EntryDate DATE,@Amount DECIMAL(9,2),@Reason NVARCHAR(300)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC att.usp_Period_Guard @EntryDate;
        EXEC auth.usp_Access_Require @ActorUserId,'Leave.Manage';
        EXEC auth.usp_Access_Require @ActorUserId,'Leave.Manage',@EmployeeId;
        DECLARE @Policy INT,@Limit DECIMAL(9,2);
        SELECT @Policy=p.LeavePolicyId,@Limit=p.NegativeLimit FROM att.ufn_Schedule(@EmployeeId,@EntryDate) s
        JOIN lv.LeavePolicy p ON s.LocationId=p.LocationId AND p.LeaveTypeId=@LeaveTypeId
        WHERE @EntryDate BETWEEN p.EffectiveFrom AND ISNULL(p.EffectiveTo,'99991231');
        IF @Policy IS NULL OR @Amount=0 THROW 50409, 'Policy or amount required.', 1;
        INSERT lv.LeaveLedger(EmployeeId,LeaveTypeId,LeavePolicyId,EntryDate,Kind,Amount,Reason,CreatedBy)
        VALUES(@EmployeeId,@LeaveTypeId,@Policy,@EntryDate,'Adjustment',@Amount,@Reason,@ActorUserId);
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Adjust','lv.LeaveLedger',SCOPE_IDENTITY());
        IF EXISTS(SELECT 1 FROM lv.ufn_Available(@EmployeeId,@LeaveTypeId,@EntryDate) WHERE Available < -@Limit)
            OR EXISTS(SELECT 1 FROM lv.ufn_BalanceViolation(@EmployeeId,@LeaveTypeId,@EntryDate))
            THROW 50409, 'Insufficient balance.', 1;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE lv.usp_Ledger_Accrue
    @ActorUserId INT, @Month DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC att.usp_Period_Guard @Month;
        EXEC auth.usp_Access_Require @ActorUserId,'Leave.Manage';
        IF DAY(@Month)<>1 OR @Month>CONVERT(DATE,DATEADD(MINUTE,330,SYSUTCDATETIME()))
            THROW 50409, 'Invalid month.', 1;
        -- Select the first eligible date per employee/type in this posting month.
        WITH Eligible AS (
            SELECT e.EmployeeId,p.LeaveTypeId,p.LeavePolicyId,p.AnnualDays,p.Prorate,p.CarryLimit,p.Frequency,
                p.YearStartMonth,d.WorkDate,DATEADD(DAY,p.EligibilityDays,e.DateOfJoining) EligibleFrom,
                ROW_NUMBER() OVER(PARTITION BY e.EmployeeId,p.LeaveTypeId ORDER BY d.WorkDate) rn
            FROM hr.Employee e CROSS JOIN att.ufn_Dates(@Month,EOMONTH(@Month)) d
            CROSS APPLY att.ufn_Schedule(e.EmployeeId,d.WorkDate) s
            JOIN lv.LeavePolicy p ON p.LocationId=s.LocationId AND d.WorkDate BETWEEN p.EffectiveFrom AND ISNULL(p.EffectiveTo,'99991231')
            JOIN lv.LeaveType t ON t.LeaveTypeId=p.LeaveTypeId AND t.IsActive=1
            WHERE d.WorkDate>=DATEADD(DAY,p.EligibilityDays,e.DateOfJoining)
                AND d.WorkDate<=CONVERT(DATE,DATEADD(MINUTE,330,SYSUTCDATETIME()))
        )
        SELECT EmployeeId,LeaveTypeId,LeavePolicyId,AnnualDays,Prorate,CarryLimit,Frequency,YearStartMonth,WorkDate,EligibleFrom,
            (MONTH(@Month)-YearStartMonth+12)%12 AS PeriodIndex
        INTO #Due FROM Eligible WHERE rn=1;
        DECLARE @Posted TABLE(Id INT);
        -- Expire excess prior-year credit before adding the new grant.
        INSERT lv.LeaveLedger(EmployeeId,LeaveTypeId,LeavePolicyId,EntryDate,Kind,Amount,CreatedBy)
        OUTPUT inserted.LeaveLedgerId INTO @Posted
        SELECT d.EmployeeId,d.LeaveTypeId,d.LeavePolicyId,@Month,'Expiry',d.CarryLimit-b.Balance,@ActorUserId
        FROM #Due d CROSS APPLY (SELECT SUM(Amount) Balance FROM lv.LeaveLedger
            WHERE EmployeeId=d.EmployeeId AND LeaveTypeId=d.LeaveTypeId AND EntryDate<@Month) b
        WHERE d.PeriodIndex=0 AND b.Balance>d.CarryLimit AND NOT EXISTS(SELECT 1 FROM lv.LeaveLedger
            WHERE EmployeeId=d.EmployeeId AND LeaveTypeId=d.LeaveTypeId AND EntryDate=@Month AND Kind='Expiry');
        INSERT lv.LeaveLedger(EmployeeId,LeaveTypeId,LeavePolicyId,EntryDate,Kind,Amount,CreatedBy)
        OUTPUT inserted.LeaveLedgerId INTO @Posted
        SELECT d.EmployeeId,d.LeaveTypeId,d.LeavePolicyId,d.WorkDate,'Accrual',
            CASE WHEN d.Frequency='Monthly' THEN
                (ROUND(d.AnnualDays*(PeriodIndex+1)/12,2)-ROUND(d.AnnualDays*PeriodIndex/12,2)) *
                CASE WHEN d.Prorate=1 THEN (1.0+DATEDIFF(DAY,d.WorkDate,EOMONTH(@Month)))/DAY(EOMONTH(@Month)) ELSE 1 END
            WHEN d.Prorate=0 THEN d.AnnualDays ELSE d.AnnualDays*(1.0+DATEDIFF(DAY,d.WorkDate,y.LastDate))/
                (1+DATEDIFF(DAY,y.FirstDate,y.LastDate)) END,@ActorUserId
        FROM #Due d CROSS APPLY (SELECT DATEADD(MONTH,-PeriodIndex,@Month) FirstDate,
            EOMONTH(@Month,11-PeriodIndex) LastDate) y
        WHERE d.Frequency<>'Manual' AND d.AnnualDays>0
            AND (d.Frequency='Monthly' OR PeriodIndex=0 OR EligibleFrom>=@Month)
            AND NOT EXISTS(SELECT 1 FROM lv.LeaveLedger l WHERE l.EmployeeId=d.EmployeeId AND l.LeaveTypeId=d.LeaveTypeId
                AND l.Kind='Accrual' AND l.EntryDate BETWEEN IIF(d.Frequency='Monthly',@Month,y.FirstDate) AND EOMONTH(@Month));
        IF EXISTS(SELECT 1 FROM #Due d CROSS APPLY lv.ufn_BalanceViolation(d.EmployeeId,d.LeaveTypeId,@Month) b)
            THROW 50409, 'Year close conflicts with reservations.', 1;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) SELECT @ActorUserId,'Post','lv.LeaveLedger',Id FROM @Posted;
        SELECT COUNT(*) FROM @Posted;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE lv.usp_Type_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Leave.Read', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    
    
    SELECT t.LeaveTypeId AS Id, t.Code, t.Name, t.IsPaid, t.IsActive, t.RowVer, ROW_NUMBER() OVER (ORDER BY t.Code) AS Seq
    INTO #Rows
    FROM lv.LeaveType t WHERE 1=1
     AND (@Search IS NULL OR CHARINDEX(@Search,t.Code+' '+t.Name)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, Code, Name, IsPaid, IsActive, RowVer
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE lv.usp_Policy_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Leave.Manage';
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    
    
    SELECT p.LeavePolicyId AS Id, p.LocationId, l.Name AS LocationName, p.LeaveTypeId, t.Name, p.EffectiveFrom, p.EffectiveTo, p.YearStartMonth, p.Frequency, p.AnnualDays, p.Prorate, p.EligibilityDays, p.CarryLimit, p.AllowHalf, p.Sandwich, p.NegativeLimit, p.MinDays, p.MaxDays, p.RowVer, ROW_NUMBER() OVER (ORDER BY p.EffectiveFrom DESC,p.LeavePolicyId) AS Seq
    INTO #Rows
    FROM lv.LeavePolicy p JOIN org.Location l ON l.LocationId=p.LocationId JOIN lv.LeaveType t ON t.LeaveTypeId=p.LeaveTypeId WHERE 1=1
     AND (@Search IS NULL OR CHARINDEX(@Search,l.Name+' '+t.Name)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, LocationId, LocationName, LeaveTypeId, Name, EffectiveFrom, EffectiveTo, YearStartMonth, Frequency, AnnualDays, Prorate, EligibilityDays, CarryLimit, AllowHalf, Sandwich, NegativeLimit, MinDays, MaxDays, RowVer
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE lv.usp_Ledger_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Leave.Read', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    IF @Month IS NULL OR DAY(@Month)<>1 THROW 50409, 'Month required.', 1;
    
    SELECT l.LeaveLedgerId AS Id, e.EmployeeCode, t.Name, l.EntryDate, l.Kind, l.Amount, l.LeaveRequestId, l.Reason, ROW_NUMBER() OVER (ORDER BY l.EntryDate DESC,l.LeaveLedgerId DESC) AS Seq
    INTO #Rows
    FROM hr.ufn_EmployeeScope(@ActorUserId,'Leave.Read') s JOIN hr.Employee e ON e.EmployeeId=s.EmployeeId
    JOIN lv.LeaveLedger l ON l.EmployeeId=s.EmployeeId JOIN lv.LeaveType t ON t.LeaveTypeId=l.LeaveTypeId
    WHERE l.EntryDate BETWEEN @Month AND EOMONTH(@Month)
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode+' '+t.Name)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, EmployeeCode, Name, EntryDate, Kind, Amount, LeaveRequestId, Reason
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE lv.usp_Balance_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Leave.Read', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;
    IF @Month IS NULL OR DAY(@Month)<>1 THROW 50409, 'Month required.', 1;
    
    SELECT e.EmployeeId, e.EmployeeCode, t.LeaveTypeId, t.Name, COALESCE(x.Balance,0) AS Balance, b.Available, ROW_NUMBER() OVER (ORDER BY e.EmployeeCode,t.Code) AS Seq
    INTO #Rows
    FROM hr.ufn_EmployeeScope(@ActorUserId,'Leave.Read') s JOIN hr.Employee e ON e.EmployeeId=s.EmployeeId
    CROSS JOIN lv.LeaveType t CROSS APPLY lv.ufn_Available(e.EmployeeId,t.LeaveTypeId,EOMONTH(@Month)) b
    CROSS APPLY (SELECT SUM(Amount) Balance FROM lv.LeaveLedger WHERE EmployeeId=e.EmployeeId
        AND LeaveTypeId=t.LeaveTypeId AND EntryDate<=EOMONTH(@Month)) x
    WHERE t.IsActive=1
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode+' '+t.Name)>0);
    SELECT COUNT(*) FROM #Rows;
    SELECT EmployeeId, EmployeeCode, LeaveTypeId, Name, Balance, Available
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
