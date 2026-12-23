SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE pay.usp_Run_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Payroll.Read';
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;


    SELECT r.PayrollRunId AS Id, r.MonthStart AS Month, r.PaymentDate, r.State, r.Revision, r.AdminCharge, r.RowVer, c.Members, z.Net, CAST(IIF(m.UserId IS NULL,0,1) AS BIT) AS IsMaker, CAST(IIF(z.Published>0,1,0) AS BIT) AS IsPublished, r.ApprovedBy, r.LockedAtUtc, ROW_NUMBER() OVER (ORDER BY r.MonthStart DESC,r.PayrollRunId DESC) AS Seq
    INTO #Rows
    FROM pay.PayrollRun r LEFT JOIN pay.RunMaker m ON m.PayrollRunId=r.PayrollRunId AND m.UserId=@ActorUserId
    CROSS APPLY(SELECT COUNT(*) Members FROM pay.RunMember WHERE PayrollRunId=r.PayrollRunId) c
    CROSS APPLY(SELECT SUM(x.Net) Net,COUNT(s.PayslipId) Published FROM pay.PayrollRunEmployee x LEFT JOIN pay.Payslip s
        ON s.PayrollRunEmployeeId=x.PayrollRunEmployeeId WHERE x.PayrollRunId=r.PayrollRunId AND x.Revision=r.Revision AND r.State<>'Draft') z
    WHERE (@Month IS NULL OR r.MonthStart=@Month)
     AND (@Search IS NULL OR CHARINDEX(@Search,r.State)>0);
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Read','pay.usp_Run_Page',@PageNumber);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, Month, PaymentDate, State, Revision, AdminCharge, RowVer, Members, Net, IsMaker, IsPublished, ApprovedBy, LockedAtUtc
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Member_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Payroll.Read';
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;


    SELECT m.EmployeeId AS Id, e.EmployeeCode, a.Unexplained, m.ConfirmedUnpaid, m.Resolution, j.Arrears, z.PayrollRunEmployeeId AS ResultId, z.Gross, z.Net, z.Tds, z.Result, ROW_NUMBER() OVER (ORDER BY e.EmployeeCode) AS Seq
    INTO #Rows
    FROM pay.RunMember m JOIN pay.PayrollRun r ON r.PayrollRunId=m.PayrollRunId
    JOIN hr.Employee e ON e.EmployeeId=m.EmployeeId
    JOIN hr.ufn_EmployeeScope(@ActorUserId,'Payroll.Read') g ON g.EmployeeId=m.EmployeeId
    LEFT JOIN pay.PayrollRunEmployee z ON z.PayrollRunId=m.PayrollRunId AND z.Revision=r.Revision AND z.EmployeeId=m.EmployeeId AND r.State<>'Draft'
    OUTER APPLY(SELECT SUM(CASE d.Status WHEN 'Absent' THEN 1 WHEN 'Partial absence' THEN 0.5 ELSE 0 END) Unexplained
        FROM att.AttendanceDay d JOIN att.PeriodLock p ON d.PeriodLockId=p.PeriodLockId
        WHERE p.MonthStart=m.MonthStart AND p.IsLocked=1 AND d.EmployeeId=m.EmployeeId) a
    OUTER APPLY(SELECT SUM(Amount) Arrears FROM pay.PayrollAdjustment WHERE PayrollRunId=m.PayrollRunId AND EmployeeId=m.EmployeeId) j
    WHERE m.PayrollRunId=@Id
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode)>0);
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Read','pay.usp_Member_Page',@PageNumber);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, EmployeeCode, Unexplained, ConfirmedUnpaid, Resolution, Arrears, ResultId, Gross, Net, Tds, Result
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Payslip_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Payslip.Read', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;


    SELECT s.PayslipId AS Id, JSON_VALUE(z.Inputs,'$.EmployeeCode') AS EmployeeCode, r.MonthStart AS Month, r.Revision, z.Net, ROW_NUMBER() OVER (ORDER BY r.MonthStart DESC,s.PayslipId) AS Seq
    INTO #Rows
    FROM pay.Payslip s JOIN pay.PayrollRunEmployee z ON s.PayrollRunEmployeeId=z.PayrollRunEmployeeId
    JOIN hr.ufn_EmployeeScope(@ActorUserId,'Payslip.Read') g ON g.EmployeeId=z.EmployeeId
    JOIN pay.PayrollRun r ON r.PayrollRunId=z.PayrollRunId AND r.Revision=z.Revision
    WHERE r.State='Locked'
     AND (@Search IS NULL OR CHARINDEX(@Search,JSON_VALUE(z.Inputs,'$.EmployeeCode'))>0);
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Read','pay.usp_Payslip_Page',@PageNumber);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, EmployeeCode, Month, Revision, Net
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
IF OBJECT_ID(N'pay.TaxDeposit',N'U') IS NULL
CREATE TABLE pay.TaxDeposit(
    TaxDepositId INT IDENTITY CONSTRAINT PK_TaxDeposit PRIMARY KEY,
    PayrollRunId INT NOT NULL UNIQUE REFERENCES pay.PayrollRun(PayrollRunId),
    Challan VARCHAR(40) NOT NULL, Deposited DATE NOT NULL, Amount DECIMAL(18,2) NOT NULL,
    CreatedBy INT NOT NULL,CreatedAtUtc DATETIME2(3) NOT NULL DEFAULT SYSUTCDATETIME(),
    ModifiedBy INT NULL,ModifiedAtUtc DATETIME2(3) NULL,RowVer ROWVERSION NOT NULL
);
GO
CREATE OR ALTER PROCEDURE pay.usp_Deposit_Create
    @ActorUserId INT,@Id INT,@Challan VARCHAR(40),@Deposited DATE,@Amount DECIMAL(18,2)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRANSACTION;
    EXEC pay.usp_WriteGuard;
    EXEC auth.usp_Access_Require @ActorUserId,'Tax.Review';
    IF @Amount<=0 OR NOT EXISTS(SELECT 1 FROM pay.PayrollRun r JOIN pay.PayrollRunEmployee z
        ON r.PayrollRunId=z.PayrollRunId AND r.Revision=z.Revision WHERE r.State='Locked'
        AND r.PayrollRunId=@Id AND r.PaymentDate<=@Deposited GROUP BY r.PayrollRunId HAVING SUM(z.Tds)=@Amount)
        THROW 50409,'Deposit must equal locked TDS.',1;
    INSERT pay.TaxDeposit(PayrollRunId,Challan,Deposited,Amount,CreatedBy) VALUES(@Id,@Challan,@Deposited,@Amount,@ActorUserId);
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Create','pay.TaxDeposit',SCOPE_IDENTITY());
    COMMIT TRANSACTION;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Output_Read
    @ActorUserId INT,@Id INT,@Kind VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @Permission NVARCHAR(100)=CASE @Kind WHEN 'Pdf' THEN 'Payslip.Read' WHEN 'Bank' THEN 'Payroll.Export' ELSE 'Report.Payroll' END,
        @Start DATE,@End DATE,@Date DATE,@List BIT=IIF(@Kind='Pdf',1,0);
    EXEC auth.usp_Access_Require @ActorUserId,@Permission,@List=@List;
    IF @Kind IN ('Form138','Form130')
    BEGIN
        SELECT @Date=PaymentDate FROM pay.PayrollRun WHERE PayrollRunId=@Id AND State='Locked';
        SET @Start=DATEFROMPARTS(YEAR(@Date)-IIF(MONTH(@Date)<4,1,0),4,1);
        IF @Kind='Form138' SET @Start=DATEADD(QUARTER,DATEDIFF(QUARTER,@Start,@Date),@Start);
        SET @End=DATEADD(MONTH,IIF(@Kind='Form138',3,12),@Start);
    END;
    SELECT r.PayrollRunId AS RunId,r.MonthStart AS Month,r.PaymentDate,r.Revision,r.AdminCharge,z.EmployeeId,
        JSON_VALUE(z.Inputs,'$.EmployeeCode') EmployeeCode,z.PayrollRunEmployeeId ResultId,z.Result,z.Net,z.Tds,
        d.Challan,d.Deposited
    INTO #Export
    FROM pay.PayrollRunEmployee z JOIN pay.PayrollRun r ON z.PayrollRunId=r.PayrollRunId AND r.Revision=z.Revision
    LEFT JOIN pay.Payslip s ON s.PayrollRunEmployeeId=z.PayrollRunEmployeeId
    LEFT JOIN pay.TaxDeposit d ON d.PayrollRunId=r.PayrollRunId
    JOIN hr.ufn_EmployeeScope(@ActorUserId,@Permission) g ON g.EmployeeId=z.EmployeeId
    WHERE r.State='Locked' AND ((@Kind='Pdf' AND s.PayslipId=@Id)
        OR (@Kind IN ('PF','ESI','PT','LWF','Bank') AND r.PayrollRunId=@Id)
        OR (r.PaymentDate>=@Start AND r.PaymentDate<@End));
    IF NOT EXISTS(SELECT 1 FROM #Export) THROW 50404,'No released results.',1;
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId)
    SELECT @ActorUserId,CONCAT('Export',@Kind),'pay.PayrollRunEmployee',ResultId FROM #Export;
    SELECT * FROM #Export ORDER BY EmployeeId,PaymentDate;
END;
GO
