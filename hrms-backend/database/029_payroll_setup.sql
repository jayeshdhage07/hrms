SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE pay.usp_Component_Create
    @ActorUserId INT, @Code VARCHAR(20),@Name NVARCHAR(100),@Kind VARCHAR(16),@Taxable BIT,@PtIncluded BIT,@Prorate BIT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC pay.usp_WriteGuard;
        EXEC auth.usp_Access_Require @ActorUserId,'Payroll.Configure';
        INSERT pay.SalaryComponent(Code,Name,Kind,Taxable,PtIncluded,Prorate,CreatedBy)
        VALUES(@Code,@Name,@Kind,@Taxable,@PtIncluded,@Prorate,@ActorUserId);
        DECLARE @New INT=CONVERT(INT,SCOPE_IDENTITY());
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Create','pay.SalaryComponent',@New);
        SELECT SalaryComponentId,RowVer FROM pay.SalaryComponent WHERE SalaryComponentId=@New;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Structure_Create
    @ActorUserId INT, @Name NVARCHAR(100),@Lines NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC pay.usp_WriteGuard;
        EXEC auth.usp_Access_Require @ActorUserId,'Payroll.Configure';
        SELECT ComponentId,BaseId,Amount INTO #Parts FROM OPENJSON(@Lines)
        WITH(ComponentId INT,BaseId INT,Amount DECIMAL(18,2));
        IF (SELECT COUNT(*) FROM #Parts) NOT BETWEEN 1 AND 100
            OR NOT EXISTS(SELECT 1 FROM #Parts x JOIN pay.SalaryComponent c ON c.SalaryComponentId=x.ComponentId WHERE c.Kind='Wage')
            OR EXISTS(SELECT 1 FROM #Parts x WHERE x.BaseId IS NOT NULL AND NOT EXISTS(SELECT 1 FROM #Parts b WHERE b.ComponentId=x.BaseId))
            THROW 50409,'Invalid salary structure.',1;
        INSERT pay.SalaryStructure(Name,CreatedBy) VALUES(@Name,@ActorUserId);
        DECLARE @Id INT=SCOPE_IDENTITY();
        INSERT pay.StructureComponent(SalaryStructureId,SalaryComponentId,BaseId,Amount,CreatedBy)
        SELECT @Id,ComponentId,BaseId,Amount,@ActorUserId FROM #Parts;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId)
        SELECT @ActorUserId,'Create','pay.StructureComponent',StructureComponentId FROM pay.StructureComponent WHERE SalaryStructureId=@Id;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Create','pay.SalaryStructure',@Id);
        SELECT SalaryStructureId,RowVer FROM pay.SalaryStructure WHERE SalaryStructureId=@Id;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Salary_Create
    @ActorUserId INT, @EmployeeId INT,@StructureId INT,@EffectiveFrom DATE,@EffectiveTo DATE,@PfMode VARCHAR(10),
    @Pension BIT,@Vpf DECIMAL(18,2),@EsiMode VARCHAR(12),@Disability BIT,@ExemptEmployee BIT,@ExemptEmployer BIT,@Lwf BIT,@PtExempt BIT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC pay.usp_WriteGuard;
        EXEC auth.usp_Access_Require @ActorUserId,'Salary.Manage',@EmployeeId;
        IF EXISTS(SELECT 1 FROM pay.EmployeeSalary WHERE EmployeeId=@EmployeeId AND EffectiveFrom<=ISNULL(@EffectiveTo,'99991231')
            AND ISNULL(EffectiveTo,'99991231')>=@EffectiveFrom) THROW 50409,'Salary dates overlap.',1;
        IF EXISTS(SELECT 1 FROM pay.RunMember m JOIN pay.PayrollRun r ON r.PayrollRunId=m.PayrollRunId
            WHERE m.EmployeeId=@EmployeeId AND r.State='Locked' AND EOMONTH(m.MonthStart)>=@EffectiveFrom
                AND m.MonthStart<=ISNULL(@EffectiveTo,'99991231')) THROW 50409,'Salary affects a locked run.',1;
        INSERT pay.EmployeeSalary(EmployeeId,SalaryStructureId,EffectiveFrom,EffectiveTo,PfMode,Pension,Vpf,EsiMode,Disability,
            ExemptEmployee,ExemptEmployer,Lwf,PtExempt,CreatedBy)
        VALUES(@EmployeeId,@StructureId,@EffectiveFrom,@EffectiveTo,@PfMode,@Pension,@Vpf,@EsiMode,@Disability,
            @ExemptEmployee,@ExemptEmployer,@Lwf,@PtExempt,@ActorUserId);
        DECLARE @New INT=CONVERT(INT,SCOPE_IDENTITY());
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Create','pay.EmployeeSalary',@New);
        SELECT EmployeeSalaryId,RowVer FROM pay.EmployeeSalary WHERE EmployeeSalaryId=@New;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Salary_Close
    @ActorUserId INT, @Id INT,@RowVer BINARY(8),@EffectiveTo DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC pay.usp_WriteGuard;
        DECLARE @Employee INT=(SELECT EmployeeId FROM pay.EmployeeSalary WHERE EmployeeSalaryId=@Id);
        EXEC auth.usp_Access_Require @ActorUserId,'Salary.Manage',@Employee;
        IF EXISTS(SELECT 1 FROM pay.RunMember m JOIN pay.PayrollRun r ON r.PayrollRunId=m.PayrollRunId
            WHERE m.EmployeeId=@Employee AND r.State='Locked' AND EOMONTH(m.MonthStart)>@EffectiveTo)
            THROW 50409,'Salary affects a locked run.',1;
        UPDATE pay.EmployeeSalary SET EffectiveTo=@EffectiveTo,ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME()
        WHERE EmployeeSalaryId=@Id AND RowVer=@RowVer AND (EffectiveTo IS NULL OR EffectiveTo>@EffectiveTo);
        IF @@ROWCOUNT<>1 THROW 50409,'Salary changed.',1;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Close','pay.EmployeeSalary',@Id);
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Tax_Submit
    @ActorUserId INT, @EmployeeId INT=NULL,@TaxYear INT,@Regime VARCHAR(4),@Savings DECIMAL(18,2),@OtherDeductions DECIMAL(18,2),
    @Exemptions DECIMAL(18,2),@PreviousIncome DECIMAL(18,2),@PreviousTds DECIMAL(18,2),@OtherIncome DECIMAL(18,2),
    @Relief DECIMAL(18,2),@AnnualPt DECIMAL(18,2),@FutureSalary DECIMAL(18,2)=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC pay.usp_WriteGuard;
        IF @EmployeeId IS NULL
        BEGIN
            SELECT @EmployeeId=EmployeeId FROM auth.AppUser WHERE UserId=@ActorUserId;
            IF @EmployeeId IS NULL THROW 50403,'Employee required.',1;
            EXEC auth.usp_Access_Require @ActorUserId,'Tax.Submit',@EmployeeId;
        END
        ELSE EXEC auth.usp_Access_Require @ActorUserId,'Tax.Review',@EmployeeId;
        IF EXISTS(SELECT 1 FROM pay.TaxDeclaration WHERE EmployeeId=@EmployeeId AND TaxYear=@TaxYear AND Status='Submitted')
            THROW 50409,'Review pending declaration first.',1;
        INSERT pay.TaxDeclaration(EmployeeId,TaxYear,Regime,Savings,OtherDeductions,Exemptions,PreviousIncome,PreviousTds,
            OtherIncome,Relief,AnnualPt,FutureSalary,Status,CreatedBy)
        VALUES(@EmployeeId,@TaxYear,@Regime,@Savings,@OtherDeductions,@Exemptions,@PreviousIncome,@PreviousTds,
            @OtherIncome,@Relief,@AnnualPt,@FutureSalary,'Submitted',@ActorUserId);
        DECLARE @New INT=CONVERT(INT,SCOPE_IDENTITY());
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Submit','pay.TaxDeclaration',@New);
        SELECT TaxDeclarationId,RowVer FROM pay.TaxDeclaration WHERE TaxDeclarationId=@New;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Tax_Review
    @ActorUserId INT, @Id INT,@RowVer BINARY(8),@Accept BIT,@Note NVARCHAR(300)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC pay.usp_WriteGuard;
        DECLARE @Employee INT,@Year INT;
        SELECT @Employee=EmployeeId,@Year=TaxYear FROM pay.TaxDeclaration WHERE TaxDeclarationId=@Id AND Status='Submitted' AND RowVer=@RowVer;
        IF @Employee IS NULL THROW 50409,'Declaration changed.',1;
        EXEC auth.usp_Access_Require @ActorUserId,'Tax.Review',@Employee;
        IF EXISTS(SELECT 1 FROM auth.AppUser WHERE UserId=@ActorUserId AND EmployeeId=@Employee)
            THROW 50403,'Cannot verify own declaration.',1;
        IF @Accept=1
        BEGIN
            INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) SELECT @ActorUserId,'Supersede','pay.TaxDeclaration',TaxDeclarationId
            FROM pay.TaxDeclaration WHERE EmployeeId=@Employee AND TaxYear=@Year AND Status='Verified';
            UPDATE pay.TaxDeclaration SET Status='Superseded',ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME()
            WHERE EmployeeId=@Employee AND TaxYear=@Year AND Status='Verified';
        END;
        UPDATE pay.TaxDeclaration SET Status=IIF(@Accept=1,'Verified','Rejected'),ReviewedBy=@ActorUserId,ReviewNote=@Note,
            ModifiedAtUtc=SYSUTCDATETIME(),ModifiedBy=@ActorUserId WHERE TaxDeclarationId=@Id;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Review','pay.TaxDeclaration',@Id);
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Component_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Payroll.Configure';
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;


    SELECT SalaryComponentId AS Id, Code, Name, Kind, Taxable, PtIncluded, Prorate, ROW_NUMBER() OVER (ORDER BY Code) AS Seq
    INTO #Rows
    FROM pay.SalaryComponent WHERE 1=1
     AND (@Search IS NULL OR CHARINDEX(@Search,Code+' '+Name)>0);
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Read','pay.usp_Component_Page',@PageNumber);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, Code, Name, Kind, Taxable, PtIncluded, Prorate
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Structure_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Payroll.Configure';
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;


    SELECT s.SalaryStructureId AS Id, s.Name, x.Detail, ROW_NUMBER() OVER (ORDER BY s.Name) AS Seq
    INTO #Rows
    FROM pay.SalaryStructure s CROSS APPLY (SELECT STRING_AGG(CONVERT(NVARCHAR(MAX),CONCAT(c.Code,' ',l.Amount,CASE WHEN b.Code IS NULL THEN '' ELSE '% of '+b.Code END)),', ') Detail
        FROM pay.StructureComponent l JOIN pay.SalaryComponent c ON c.SalaryComponentId=l.SalaryComponentId
        LEFT JOIN pay.SalaryComponent b ON b.SalaryComponentId=l.BaseId WHERE l.SalaryStructureId=s.SalaryStructureId) x WHERE 1=1
     AND (@Search IS NULL OR CHARINDEX(@Search,s.Name)>0);
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Read','pay.usp_Structure_Page',@PageNumber);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, Name, Detail
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Salary_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Salary.Manage';
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;


    SELECT s.EmployeeSalaryId AS Id, e.EmployeeCode, v.Name, s.EffectiveFrom, s.EffectiveTo, s.PfMode, s.Pension, s.Vpf, s.EsiMode, s.Lwf, s.PtExempt, s.RowVer, ROW_NUMBER() OVER (ORDER BY e.EmployeeCode,s.EffectiveFrom DESC) AS Seq
    INTO #Rows
    FROM pay.EmployeeSalary s JOIN hr.Employee e ON e.EmployeeId=s.EmployeeId JOIN pay.SalaryStructure v ON v.SalaryStructureId=s.SalaryStructureId
    JOIN hr.ufn_EmployeeScope(@ActorUserId,'Salary.Manage') g ON g.EmployeeId=e.EmployeeId WHERE 1=1
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode)>0);
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Read','pay.usp_Salary_Page',@PageNumber);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, EmployeeCode, Name, EffectiveFrom, EffectiveTo, PfMode, Pension, Vpf, EsiMode, Lwf, PtExempt, RowVer
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Tax_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Month DATE=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Tax.Read', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;


    SELECT t.TaxDeclarationId AS Id, e.EmployeeCode, t.TaxYear, t.Regime, t.Savings, t.OtherDeductions, t.Exemptions, t.PreviousIncome, t.PreviousTds, t.OtherIncome, t.Relief, t.AnnualPt, t.FutureSalary, t.Status, t.ReviewNote, t.RowVer, ROW_NUMBER() OVER (ORDER BY t.TaxDeclarationId DESC) AS Seq
    INTO #Rows
    FROM pay.TaxDeclaration t JOIN hr.Employee e ON e.EmployeeId=t.EmployeeId
    JOIN hr.ufn_EmployeeScope(@ActorUserId,'Tax.Read') g ON g.EmployeeId=t.EmployeeId WHERE 1=1
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode+' '+t.Status)>0);
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Read','pay.usp_Tax_Page',@PageNumber);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, EmployeeCode, TaxYear, Regime, Savings, OtherDeductions, Exemptions, PreviousIncome, PreviousTds, OtherIncome, Relief, AnnualPt, FutureSalary, Status, ReviewNote, RowVer
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
