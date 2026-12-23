-- Local Phase 5.1 sample company only. No production entitlements or official holidays.
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF DB_NAME()<>'HRMS_Dev' OR CONNECTIONPROPERTY('net_transport')<>'Shared memory'
    OR NOT EXISTS(SELECT 1 FROM audit.AuditLog WHERE Action='DemoSeedCompleted' AND EntityName='HRMS.Demo.Workforce.v1')
    THROW 51020, 'Requires the local workforce demo.', 1;
BEGIN TRY
    BEGIN TRANSACTION;
    EXEC att.usp_Period_Guard;
    IF EXISTS(SELECT 1 FROM audit.AuditLog WHERE Action='DemoSeedCompleted' AND EntityName='HRMS.Demo.Time.v1')
    BEGIN
        PRINT 'Time demo already loaded. No changes.';
        COMMIT;
        RETURN;
    END;
    DECLARE @Hr INT=(SELECT UserId FROM auth.AppUser WHERE Email='hradmin@hrms.example');
    IF @Hr IS NULL OR EXISTS(SELECT 1 FROM lv.LeaveType) OR EXISTS(SELECT 1 FROM att.AttendancePunch)
        OR EXISTS(SELECT 1 FROM org.HolidayCalendar)
        OR (SELECT COUNT(*) FROM org.Shift WHERE Code IN ('SH1','SH2','SH3') AND WeeklyOffMask IS NULL)<>3
        THROW 51021, 'Existing configuration or missing demo account. Stopping.', 1;
    DECLARE @Today DATE=DATEADD(MINUTE,330,SYSUTCDATETIME()), @Month DATE, @Year DATE, @Last DATE;
    SELECT @Month=DATEFROMPARTS(YEAR(@Today),MONTH(@Today),1),@Year=DATEFROMPARTS(YEAR(@Today),1,1),
        @Last=DATEFROMPARTS(YEAR(@Today),12,31);
    DECLARE @New TABLE(Id INT,RowVer BINARY(8));
    DECLARE @N INT=1,@Code NVARCHAR(20),@Name NVARCHAR(100),@Id INT,@Version BINARY(8),
        @Start TIME,@End TIME,@Location INT,@Calendar INT,@Holiday DATE,@Type INT,@Paid BIT;
    WHILE @N<=3
    BEGIN
        SELECT @Id=ShiftId,@Code=Code,@Name=Name,@Start=StartTime,@End=EndTime,@Version=RowVer FROM org.Shift WHERE Code=CONCAT('SH',@N);
        INSERT @New EXEC org.usp_Shift_Update @Hr,@Id,@Version,@Code,@Name,@Start,@End,0,96,1;
        SET @N+=1;
    END;
    DECLARE @Types TABLE (N INT,Code NVARCHAR(20),Name NVARCHAR(100),Paid BIT);
    INSERT @Types VALUES (1,'DEMO-CL','Casual leave (demo)',1),(2,'DEMO-SL','Sick leave (demo)',1),
        (3,'DEMO-EL','Earned leave (demo)',1),(4,'DEMO-CO','Compensatory off (demo)',1),(5,'DEMO-LWP','Leave without pay (demo)',0);
    SET @N=1;
    WHILE @N<=5
    BEGIN
        SELECT @Code=Code,@Name=Name,@Paid=Paid FROM @Types WHERE N=@N;
        INSERT @New EXEC lv.usp_Type_Save @Hr,@Code,@Name,@Paid,1;
        SET @N+=1;
    END;
    SET @N=1;
    WHILE @N<=5
    BEGIN
        SELECT @Location=LocationId FROM org.Location WHERE Code=CONCAT('LOC00',@N);
        INSERT @New EXEC org.usp_HolidayCalendar_Create @Hr,@Location,N'Demo calendar',@Year,@Last;
        SELECT @Calendar=HolidayCalendarId FROM org.HolidayCalendar WHERE LocationId=@Location;
        SET @Holiday=DATEADD(DAY,19+@N,@Month);
        INSERT @New EXEC org.usp_Holiday_Create @Hr,@Calendar,@Holiday,N'Sample local holiday';
        DECLARE @K INT=1;
        WHILE @K<=5
        BEGIN
            SELECT @Type=t.LeaveTypeId FROM lv.LeaveType t JOIN @Types v ON t.Code=v.Code WHERE v.N=@K;
            -- Manual sample balances only. There is no automatic entitlement.
            DECLARE @Negative DECIMAL(9,2)=IIF(@K=5,30,0),@Sandwich BIT=IIF(@K=3,1,0);
            INSERT @New EXEC lv.usp_Policy_Create @Hr,@Type,@Location,@Year,@Last,1,'Manual',0,0,0,0,1,@Sandwich,@Negative,0.5,30;
            SET @K+=1;
        END;
        SET @N+=1;
    END;
    DECLARE @Employee INT,@User INT,@D DATE,@In DATETIME2(3),@Out DATETIME2(3),@Json NVARCHAR(MAX);
    DECLARE @Import TABLE(LineNumber INT, Outcome VARCHAR(40));
    SET @N=1;
    WHILE @N<=50
    BEGIN
        SET @Code=CONCAT('EMP',RIGHT('000'+CONVERT(VARCHAR(3),@N),3));
        SET @Employee=(SELECT EmployeeId FROM hr.Employee WHERE EmployeeCode=@Code AND WorkEmail LIKE '%@hrms.example' AND IsDeleted=0);
        IF @Employee IS NULL THROW 51022, 'Expected original demo directory.', 1;
        SET @K=1;
        WHILE @K<=4
        BEGIN
            SELECT @Type=t.LeaveTypeId FROM lv.LeaveType t JOIN @Types v ON t.Code=v.Code WHERE v.N=@K;
            EXEC lv.usp_Ledger_Adjust @Hr,@Employee,@Type,@Month,5,N'Synthetic opening balance';
            SET @K+=1;
        END;
        SELECT @D=MIN(d.WorkDate) FROM att.ufn_Dates(@Month,EOMONTH(@Month)) d
        CROSS APPLY att.ufn_Schedule(@Employee,d.WorkDate) s WHERE s.IsOff=0 AND s.IsHoliday=0 AND d.WorkDate<@Today;
        IF @D IS NOT NULL
        BEGIN
            SELECT @In=DATEADD(MINUTE,DATEDIFF(MINUTE,'00:00',StartTime)-330,CONVERT(DATETIME2,@D)),
                @Out=DATEADD(MINUTE,DATEDIFF(MINUTE,'00:00',EndTime)-330,CONVERT(DATETIME2,@D))
                FROM att.ufn_Schedule(@Employee,@D);
            SET @Json=(SELECT n LineNumber,@Code EmployeeCode,v.Stamp AtUtc,v.Kind Direction,'DEMO' DeviceId
                FROM (VALUES(1,@In,'IN'),(2,@Out,'OUT')) v(n,Stamp,Kind) WHERE @N<>8 OR n=1 FOR JSON PATH);
            INSERT @Import EXEC att.usp_Punch_Import @Hr,@Json,1;
            IF @N=8
            BEGIN
                SET @User=(SELECT UserId FROM auth.AppUser WHERE EmployeeId=@Employee);
                EXEC att.usp_Regularization_Request @User,@D,@In,@Out,'Demo missing check-out';
            END;
        END;
        IF @N BETWEEN 8 AND 12
        BEGIN
            SELECT @User=UserId FROM auth.AppUser WHERE EmployeeId=@Employee;
            SELECT @Type=LeaveTypeId FROM lv.LeaveType WHERE Code='DEMO-CL';
            SELECT @D=MIN(d.WorkDate) FROM att.ufn_Dates(DATEADD(DAY,@N,@Month),EOMONTH(@Month)) d
            CROSS APPLY att.ufn_Schedule(@Employee,d.WorkDate) s WHERE s.IsOff=0 AND s.IsHoliday=0;
            DECLARE @Portion VARCHAR(4)=IIF(@N=9,'AM','Full');
            INSERT @New EXEC lv.usp_Request_Apply @User,@Type,@D,@D,@Portion,N'Demo leave request';
            IF @N IN (9,11)
            BEGIN
                SELECT @Id=LeaveRequestId,@Version=RowVer FROM lv.LeaveRequest WHERE EmployeeId=@Employee;
                EXEC lv.usp_Request_Decide @Hr,@Id,@Version,'Approved';
            END;
        END;
        SET @N+=1;
    END;
    IF EXISTS(SELECT 1 FROM @Import WHERE Outcome<>'Imported') THROW 51023, 'Demo import failed.', 1;
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@Hr,'DemoSeedCompleted','HRMS.Demo.Time.v1','1');
    COMMIT;
    PRINT 'Time demo committed.';
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    THROW;
END CATCH;
