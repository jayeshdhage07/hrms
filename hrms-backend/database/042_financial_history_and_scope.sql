SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE hr.usp_Employee_Page
    @ActorUserId INT, @Search NVARCHAR(100) = NULL,
    @PageNumber INT = 1, @PageSize INT = 20, @Sort VARCHAR(32) = 'EmployeeCode', @Descending BIT = 0,
    @LocationId INT = NULL, @DepartmentId INT = NULL, @DesignationId INT = NULL, @ManagersOnly BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Directory', @List = 1;
    IF @PageNumber < 1 OR @PageSize NOT BETWEEN 1 AND 100 OR @Sort IS NULL
        OR @Sort NOT IN ('EmployeeCode', 'Name', 'DepartmentName', 'LocationName', 'DesignationName', 'DateOfJoining') THROW 50409, 'Invalid page or order.', 1;
    -- Materialize one authorized snapshot, including when the requested page is empty.
    SELECT e.EmployeeId, e.EmployeeCode, e.FirstName, e.LastName, e.WorkEmail,
        e.DateOfJoining, e.DateOfExit, e.EmploymentType, e.LocationId, l.Name AS LocationName,
        e.DepartmentId, d.Name AS DepartmentName, e.DesignationId, j.Name AS DesignationName,
        m.EmployeeId AS ManagerId, m.FirstName + N' ' + m.LastName AS ManagerName, e.GradeId, e.RowVer
    INTO #Scoped
    FROM hr.Employee AS e
    JOIN hr.ufn_EmployeeScope(@ActorUserId, N'Directory') AS s ON s.EmployeeId = e.EmployeeId
    JOIN org.Location AS l ON l.LocationId = e.LocationId
    JOIN org.Department AS d ON d.DepartmentId = e.DepartmentId
    JOIN org.Designation AS j ON j.DesignationId = e.DesignationId
    LEFT JOIN hr.Employee AS m ON m.EmployeeId = e.ManagerId AND m.IsDeleted = 0
        AND EXISTS (SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId, N'Directory') WHERE EmployeeId = m.EmployeeId)
    WHERE (@LocationId IS NULL OR e.LocationId = @LocationId)
      AND (@DepartmentId IS NULL OR e.DepartmentId = @DepartmentId)
      AND (@DesignationId IS NULL OR e.DesignationId = @DesignationId)
      AND (@ManagersOnly = 0 OR e.DateOfExit IS NULL)
      AND (@Search IS NULL OR CHARINDEX(@Search, e.EmployeeCode) > 0
        OR CHARINDEX(@Search, e.FirstName + N' ' + e.LastName) > 0
        OR CHARINDEX(@Search, e.WorkEmail) > 0);
    SELECT COUNT(*) FROM #Scoped;
    SELECT EmployeeId, EmployeeCode, FirstName, LastName, WorkEmail, DateOfJoining, DateOfExit, EmploymentType, LocationId, LocationName, DepartmentId, DepartmentName, DesignationId, DesignationName, ManagerId, ManagerName, GradeId, RowVer
    FROM #Scoped
    ORDER BY
        CASE WHEN @Sort = 'EmployeeCode' AND @Descending = 0 THEN EmployeeCode END ASC,
        CASE WHEN @Sort = 'EmployeeCode' AND @Descending = 1 THEN EmployeeCode END DESC,
        CASE WHEN @Sort = 'Name' AND @Descending = 0 THEN FirstName + N' ' + LastName END ASC,
        CASE WHEN @Sort = 'Name' AND @Descending = 1 THEN FirstName + N' ' + LastName END DESC,
        CASE WHEN @Sort = 'DepartmentName' AND @Descending = 0 THEN DepartmentName END ASC,
        CASE WHEN @Sort = 'DepartmentName' AND @Descending = 1 THEN DepartmentName END DESC,
        CASE WHEN @Sort = 'LocationName' AND @Descending = 0 THEN LocationName END ASC,
        CASE WHEN @Sort = 'LocationName' AND @Descending = 1 THEN LocationName END DESC,
        CASE WHEN @Sort = 'DesignationName' AND @Descending = 0 THEN DesignationName END ASC,
        CASE WHEN @Sort = 'DesignationName' AND @Descending = 1 THEN DesignationName END DESC,
        CASE WHEN @Sort = 'DateOfJoining' AND @Descending = 0 THEN DateOfJoining END ASC,
        CASE WHEN @Sort = 'DateOfJoining' AND @Descending = 1 THEN DateOfJoining END DESC,
        EmployeeId
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_Employee_Profile
    @ActorUserId INT, @EmployeeId INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Directory', @EmployeeId;
    SELECT e.EmployeeId, e.EmployeeCode, e.FirstName, e.LastName, e.WorkEmail,
        e.DateOfJoining, e.DateOfExit, e.EmploymentType, e.LocationId, l.Name AS LocationName,
        e.DepartmentId, d.Name AS DepartmentName, e.DesignationId, j.Name AS DesignationName,
        m.EmployeeId AS ManagerId, m.FirstName + N' ' + m.LastName AS ManagerName, e.GradeId, e.RowVer
    FROM hr.Employee AS e
    JOIN hr.ufn_EmployeeScope(@ActorUserId, N'Directory') AS s ON s.EmployeeId = e.EmployeeId
    JOIN org.Location AS l ON l.LocationId = e.LocationId
    JOIN org.Department AS d ON d.DepartmentId = e.DepartmentId
    JOIN org.Designation AS j ON j.DesignationId = e.DesignationId
    LEFT JOIN hr.Employee AS m ON m.EmployeeId = e.ManagerId AND m.IsDeleted = 0
        AND EXISTS (SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId, N'Directory') WHERE EmployeeId = m.EmployeeId)
    WHERE e.EmployeeId = @EmployeeId;
    IF @@ROWCOUNT = 0 THROW 50404, 'Employee not found.', 1;
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_EmploymentHistory_Page
    @ActorUserId INT, @EmployeeId INT, @Search NVARCHAR(100) = NULL,
    @PageNumber INT = 1, @PageSize INT = 20, @Sort VARCHAR(32) = 'EffectiveFrom', @Descending BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'History.Read', @EmployeeId;
    IF @PageNumber < 1 OR @PageSize NOT BETWEEN 1 AND 100 OR @Sort IS NULL
        OR @Sort NOT IN ('EffectiveFrom', 'LocationName', 'DepartmentName', 'DesignationName') THROW 50409, 'Invalid page or order.', 1;
    -- Materialize one authorized snapshot, including when the requested page is empty.
    SELECT h.EmploymentHistoryId, h.EmployeeId, h.LocationId, l.Name AS LocationName,
        h.DepartmentId, d.Name AS DepartmentName, h.DesignationId, j.Name AS DesignationName,
        m.EmployeeId AS ManagerId, m.FirstName + N' ' + m.LastName AS ManagerName, h.GradeId,
        h.EmploymentType, h.EffectiveFrom, h.RowVer
    INTO #Scoped
    FROM hr.EmploymentHistory AS h
    JOIN hr.ufn_EmployeeScope(@ActorUserId, N'History.Read') AS s ON s.EmployeeId = h.EmployeeId
    JOIN org.Location AS l ON l.LocationId = h.LocationId
    JOIN org.Department AS d ON d.DepartmentId = h.DepartmentId
    JOIN org.Designation AS j ON j.DesignationId = h.DesignationId
    LEFT JOIN hr.Employee AS m ON m.EmployeeId = h.ManagerId
        AND EXISTS (SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId, N'Directory') WHERE EmployeeId = m.EmployeeId)
    WHERE h.EmployeeId = @EmployeeId AND (@Search IS NULL OR CHARINDEX(@Search, l.Name) > 0
        OR CHARINDEX(@Search, d.Name) > 0 OR CHARINDEX(@Search, j.Name) > 0 OR CHARINDEX(@Search, h.EmploymentType) > 0);
    SELECT COUNT(*) FROM #Scoped;
    SELECT EmploymentHistoryId, EmployeeId, LocationId, LocationName, DepartmentId, DepartmentName, DesignationId, DesignationName, ManagerId, ManagerName, GradeId, EmploymentType, EffectiveFrom, RowVer
    FROM #Scoped
    ORDER BY
        CASE WHEN @Sort = 'EffectiveFrom' AND @Descending = 0 THEN EffectiveFrom END ASC,
        CASE WHEN @Sort = 'EffectiveFrom' AND @Descending = 1 THEN EffectiveFrom END DESC,
        CASE WHEN @Sort = 'LocationName' AND @Descending = 0 THEN LocationName END ASC,
        CASE WHEN @Sort = 'LocationName' AND @Descending = 1 THEN LocationName END DESC,
        CASE WHEN @Sort = 'DepartmentName' AND @Descending = 0 THEN DepartmentName END ASC,
        CASE WHEN @Sort = 'DepartmentName' AND @Descending = 1 THEN DepartmentName END DESC,
        CASE WHEN @Sort = 'DesignationName' AND @Descending = 0 THEN DesignationName END ASC,
        CASE WHEN @Sort = 'DesignationName' AND @Descending = 1 THEN DesignationName END DESC,
        EmploymentHistoryId DESC
    OFFSET (CONVERT(BIGINT, @PageNumber) - 1) * @PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_Employee_Delete
    @ActorUserId INT,
    @EmployeeId INT,
    @RowVer BINARY(8)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Employee.Write', @EmployeeId;
        EXEC pay.usp_WriteGuard;
        IF EXISTS(SELECT 1 FROM pay.RunMember WHERE EmployeeId=@EmployeeId)
            OR EXISTS(SELECT 1 FROM pay.EmployeeSalary WHERE EmployeeId=@EmployeeId)
            OR EXISTS(SELECT 1 FROM pay.TaxDeclaration WHERE EmployeeId=@EmployeeId)
            OR EXISTS(SELECT 1 FROM hr.ExitRequest WHERE EmployeeId=@EmployeeId)
            THROW 50409,'Employee has financial or exit history.',1;
        -- Serialise changes to reporting lines, including concurrent reciprocal moves.
        DECLARE @LockResult INT;
        EXEC @LockResult = sys.sp_getapplock @Resource = N'HRMS.ReportingLines',
            @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 10000;
        IF @LockResult < 0 THROW 50409, 'Reporting lines are busy.', 1;
        IF NOT EXISTS (SELECT 1 FROM hr.Employee WITH (UPDLOCK, HOLDLOCK) WHERE EmployeeId = @EmployeeId AND IsDeleted = 0)
            THROW 50404, 'Record not found.', 1;
        IF EXISTS (SELECT 1 FROM hr.Employee WHERE ManagerId = @EmployeeId AND IsDeleted = 0)
            THROW 50409, 'Reassign direct reports before retiring a manager.', 1;
        IF EXISTS (SELECT 1 FROM auth.AppUser WITH (HOLDLOCK) WHERE EmployeeId = @EmployeeId AND IsActive = 1)
            THROW 50409, 'Deactivate the linked account before retiring an employee.', 1;
        UPDATE hr.Employee SET IsDeleted = 1, ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE EmployeeId = @EmployeeId AND RowVer = @RowVer AND IsDeleted = 0;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT INTO audit.AuditLog (UserId, Action, EntityName, EntityId)
        VALUES (@ActorUserId, N'Delete', N'hr.Employee', CONVERT(NVARCHAR(50), @EmployeeId));
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Run_Transition
    @ActorUserId INT, @Id INT,@RowVer BINARY(8),@Action VARCHAR(12),@Reason NVARCHAR(300)=NULL,@AllowProvisional BIT=0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC pay.usp_WriteGuard;
        DECLARE @State VARCHAR(12),@Revision INT,@Payload NVARCHAR(MAX),@Permission NVARCHAR(100);
        SET @Permission=IIF(@Action='Publish','Payslip.Publish','Payroll.Approve');
        EXEC auth.usp_Access_Require @ActorUserId,@Permission;
        SELECT @State=State,@Revision=Revision FROM pay.PayrollRun WITH(UPDLOCK,HOLDLOCK)
        WHERE PayrollRunId=@Id AND RowVer=@RowVer;
        IF @State IS NULL THROW 50409,'Payroll state changed.',1;
        IF @Action IN ('Approve','Lock','Publish') AND ISNULL(@AllowProvisional,0)=0 AND NOT EXISTS(
            SELECT 1 FROM pay.RunSnapshot WHERE PayrollRunId=@Id AND Revision=@Revision AND JSON_VALUE(Payload,'$.IsVerified')='true')
            THROW 50409,'Unverified payroll policy.',1;
        IF @Action='Publish'
        BEGIN
            IF @State<>'Locked' THROW 50409,'Lock required before release.',1;
            INSERT pay.Payslip(PayrollRunEmployeeId,CreatedBy)
            SELECT PayrollRunEmployeeId,@ActorUserId FROM pay.PayrollRunEmployee WHERE PayrollRunId=@Id AND Revision=@Revision;
            INSERT audit.AuditLog(UserId,Action,EntityName,EntityId)
            SELECT @ActorUserId,'Publish','pay.Payslip',p.PayslipId FROM pay.Payslip p JOIN pay.PayrollRunEmployee z
            ON z.PayrollRunEmployeeId=p.PayrollRunEmployeeId WHERE z.PayrollRunId=@Id;
        END
        ELSE
        BEGIN
            IF EXISTS(SELECT 1 FROM pay.RunMaker WHERE PayrollRunId=@Id AND UserId=@ActorUserId)
                THROW 50403,'An independent checker is required.',1;
            IF @Action='Withdraw'
            BEGIN
                IF @State NOT IN ('Calculated','Approved') OR ISNULL(@Reason,'') COLLATE Latin1_General_100_BIN2 NOT IN ('Attendance','Salary','Tax','Other')
                    THROW 50409,'Withdrawal requires a reason.',1;
                UPDATE pay.PayrollRun SET State='Draft',ApprovedBy=NULL,ApprovedAtUtc=NULL,WithdrawalReason=@Reason,
                    ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME() WHERE PayrollRunId=@Id;
            END
            ELSE
            BEGIN
                IF @Action NOT IN ('Approve','Lock') THROW 50409,'Invalid action.',1;
                EXEC pay.usp_Run_Source @ActorUserId,@Id,@RowVer,@Action,@Payload OUTPUT;
                IF NOT EXISTS(SELECT 1 FROM pay.RunSnapshot WHERE PayrollRunId=@Id AND Revision=@Revision
                    AND Payload COLLATE Latin1_General_100_BIN2=@Payload)
                    THROW 50409,'Payroll input changed.',1;
                IF @Action='Approve'
                    UPDATE pay.PayrollRun SET State='Approved',ApprovedBy=@ActorUserId,ApprovedAtUtc=SYSUTCDATETIME(),
                        ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME() WHERE PayrollRunId=@Id;
                ELSE
                    UPDATE pay.PayrollRun SET State='Locked',LockedAtUtc=SYSUTCDATETIME(),
                        ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME() WHERE PayrollRunId=@Id;
            END;
        END;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId,Details)
        VALUES(@ActorUserId,@Action,'pay.PayrollRun',@Id,(SELECT @Revision AS Revision,IIF(@Action='Withdraw',TRIM(@Reason),NULL) AS ReasonCode FOR JSON PATH,WITHOUT_ARRAY_WRAPPER));
        SELECT PayrollRunId,RowVer FROM pay.PayrollRun WHERE PayrollRunId=@Id;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
-- SQL ownership chaining covers internal helpers. The deployment identity owns migrations and bootstrap.
REVOKE EXECUTE ON SCHEMA::auth FROM app_executor;
REVOKE EXECUTE ON SCHEMA::hr FROM app_executor;
REVOKE EXECUTE ON SCHEMA::org FROM app_executor;
REVOKE EXECUTE ON SCHEMA::lv FROM app_executor;
REVOKE EXECUTE ON SCHEMA::att FROM app_executor;
REVOKE EXECUTE ON SCHEMA::pay FROM app_executor;
REVOKE EXECUTE ON SCHEMA::audit FROM app_executor;
GRANT EXECUTE ON OBJECT::att.usp_Day_Page TO app_executor;
GRANT EXECUTE ON OBJECT::att.usp_Period_Lock TO app_executor;
GRANT EXECUTE ON OBJECT::att.usp_Period_Page TO app_executor;
GRANT EXECUTE ON OBJECT::att.usp_Period_Unlock TO app_executor;
GRANT EXECUTE ON OBJECT::att.usp_Punch_Import TO app_executor;
GRANT EXECUTE ON OBJECT::att.usp_Punch_Page TO app_executor;
GRANT EXECUTE ON OBJECT::att.usp_Punch_Web TO app_executor;
GRANT EXECUTE ON OBJECT::att.usp_Regularization_Decide TO app_executor;
GRANT EXECUTE ON OBJECT::att.usp_Regularization_Inbox TO app_executor;
GRANT EXECUTE ON OBJECT::att.usp_Regularization_Page TO app_executor;
GRANT EXECUTE ON OBJECT::att.usp_Regularization_Request TO app_executor;
GRANT EXECUTE ON OBJECT::audit.usp_Event_Page TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_Authenticator_Finish TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_Authenticator_Get TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_Password_RequestReset TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_Password_Set TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_Permission_Search TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_RefreshToken_Revoke TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_RefreshToken_Rotate TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_Role_Create TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_Role_Search TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_Role_SetPermissions TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_Separation_Expire TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_Session_Get TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_Session_Login TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_User_Create TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_User_Credentials TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_User_RevokeSessions TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_User_Search TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_User_SetRoles TO app_executor;
GRANT EXECUTE ON OBJECT::auth.usp_User_Update TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_Checklist_Page TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_Dashboard_Read TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_EmployeeBank_Create TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_EmployeeBank_Get TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_EmployeeBank_Update TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_EmployeeDocument_Content TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_EmployeeDocument_Page TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_EmployeeDocument_Prepare TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_EmployeeDocument_Register TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_EmployeeDocument_Retire TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_EmployeeIdentity_Get TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_EmployeeIdentity_Update TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_EmployeeStatutory_Create TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_EmployeeStatutory_Get TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_EmployeeStatutory_Update TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_Employee_Create TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_Employee_Delete TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_Employee_Page TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_Employee_Profile TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_Employee_Update TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_EmploymentHistory_Create TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_EmploymentHistory_Page TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_ExitPolicy_Create TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_ExitPolicy_Page TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_Owner_Page TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_Report_Page TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_Separation_Page TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_Separation_Save TO app_executor;
GRANT EXECUTE ON OBJECT::lv.usp_Balance_Page TO app_executor;
GRANT EXECUTE ON OBJECT::lv.usp_Calendar_Page TO app_executor;
GRANT EXECUTE ON OBJECT::lv.usp_Calendar_Summary TO app_executor;
GRANT EXECUTE ON OBJECT::lv.usp_Ledger_Accrue TO app_executor;
GRANT EXECUTE ON OBJECT::lv.usp_Ledger_Adjust TO app_executor;
GRANT EXECUTE ON OBJECT::lv.usp_Ledger_Page TO app_executor;
GRANT EXECUTE ON OBJECT::lv.usp_Policy_Close TO app_executor;
GRANT EXECUTE ON OBJECT::lv.usp_Policy_Create TO app_executor;
GRANT EXECUTE ON OBJECT::lv.usp_Policy_Page TO app_executor;
GRANT EXECUTE ON OBJECT::lv.usp_Request_Apply TO app_executor;
GRANT EXECUTE ON OBJECT::lv.usp_Request_Decide TO app_executor;
GRANT EXECUTE ON OBJECT::lv.usp_Request_Inbox TO app_executor;
GRANT EXECUTE ON OBJECT::lv.usp_Request_Page TO app_executor;
GRANT EXECUTE ON OBJECT::lv.usp_Type_Page TO app_executor;
GRANT EXECUTE ON OBJECT::lv.usp_Type_Save TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Department_Create TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Department_Get TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Department_Page TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Department_Update TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Designation_Create TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Designation_Get TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Designation_Page TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Designation_Update TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_HolidayCalendar_Create TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_HolidayCalendar_Page TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_HolidayCalendar_Update TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Holiday_Create TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Holiday_Page TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Holiday_Update TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Location_Create TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Location_Get TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Location_Page TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Location_Update TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_ShiftAssignment_Create TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_ShiftAssignment_Page TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_ShiftAssignment_Update TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Shift_Create TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Shift_Page TO app_executor;
GRANT EXECUTE ON OBJECT::org.usp_Shift_Update TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Component_Create TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Component_Page TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Deposit_Create TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Final_Decide TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Final_Read TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Final_Save TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Final_Source TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Member_Page TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Output_Read TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Payslip_Page TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Run_Adjust TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Run_Calculate TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Run_Create TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Run_Page TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Run_Source TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Run_Transition TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Salary_Close TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Salary_Create TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Salary_Page TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Structure_Create TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Structure_Page TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Tax_Page TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Tax_Review TO app_executor;
GRANT EXECUTE ON OBJECT::pay.usp_Tax_Submit TO app_executor;
GO
