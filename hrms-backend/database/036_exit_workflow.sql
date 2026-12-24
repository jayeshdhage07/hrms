SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE auth.usp_Separation_Expire
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @Now DATETIME2(3)=SYSUTCDATETIME(),@Today DATE=DATEADD(MINUTE,330,SYSUTCDATETIME());
    IF NOT EXISTS(SELECT 1 FROM auth.AppUser u JOIN hr.Employee e ON e.EmployeeId=u.EmployeeId WHERE e.DateOfExit<@Today AND u.IsActive=1) RETURN;
    DECLARE @Expired TABLE(Id INT PRIMARY KEY);
    BEGIN TRY
        BEGIN TRANSACTION;
        UPDATE u SET IsActive=0,ModifiedAtUtc=@Now,ModifiedBy=0
            OUTPUT inserted.UserId INTO @Expired
        FROM auth.AppUser u JOIN hr.Employee e ON u.EmployeeId=e.EmployeeId WHERE u.IsActive=1 AND e.DateOfExit<@Today;
        UPDATE t SET RevokedAtUtc=@Now FROM auth.RefreshToken t JOIN @Expired x ON x.Id=t.UserId WHERE RevokedAtUtc IS NULL;
        UPDATE t SET ClosedAtUtc=@Now,ModifiedAtUtc=@Now,ModifiedBy=0 FROM auth.PasswordResetToken t JOIN @Expired x ON x.Id=t.UserId WHERE ClosedAtUtc IS NULL;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) SELECT NULL,'ExitRevoke','auth.AppUser',Id FROM @Expired;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
CREATE OR ALTER PROCEDURE auth.usp_User_Credentials
    @Email NVARCHAR(256) = NULL, @ActorUserId INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Separation_Expire;
    SELECT u.UserId, u.PasswordHash, u.Email
    FROM auth.AppUser AS u LEFT JOIN hr.Employee AS e ON e.EmployeeId = u.EmployeeId
    WHERE ((@ActorUserId IS NULL AND u.Email = @Email) OR u.UserId = @ActorUserId)
        AND u.IsActive = 1 AND (u.EmployeeId IS NULL OR (e.IsDeleted = 0 AND (e.DateOfExit IS NULL OR e.DateOfExit>=CONVERT(DATE,DATEADD(MINUTE,330,SYSUTCDATETIME())))))
        AND (u.LockoutEndUtc IS NULL OR u.LockoutEndUtc <= SYSUTCDATETIME());
END;
GO

CREATE OR ALTER PROCEDURE auth.usp_Session_Login
    @UserId INT, @VerifiedHash NVARCHAR(500), @Succeeded BIT,
    @TokenHash VARBINARY(32), @FamilyId UNIQUEIDENTIFIER, @ExpiresAtUtc DATETIME2(3)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Separation_Expire;
    BEGIN TRY
        BEGIN TRANSACTION;
        -- A concurrent password change or lockout must win over stale verification.
        IF NOT EXISTS (SELECT 1 FROM auth.AppUser WITH (UPDLOCK, HOLDLOCK)
            WHERE UserId = @UserId AND IsActive = 1 AND PasswordHash = @VerifiedHash
            AND (LockoutEndUtc IS NULL OR LockoutEndUtc <= SYSUTCDATETIME()))
            THROW 50401, 'Invalid credentials.', 1;
        EXEC auth.usp_User_RecordLogin @UserId, @Succeeded;
        IF @Succeeded = 1
            EXEC auth.usp_RefreshToken_Create @UserId, @TokenHash, @FamilyId, @ExpiresAtUtc;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE auth.usp_Session_Get
    @UserId INT, @FamilyId UNIQUEIDENTIFIER = NULL, @TokenHash VARBINARY(32) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Separation_Expire;
    SELECT u.UserId, u.Email, u.EmployeeId, t.FamilyId
    FROM auth.AppUser AS u JOIN auth.RefreshToken AS t ON t.UserId = u.UserId
    LEFT JOIN hr.Employee AS e ON e.EmployeeId = u.EmployeeId
    WHERE u.UserId = @UserId AND u.IsActive = 1 AND (u.EmployeeId IS NULL OR (e.IsDeleted = 0 AND (e.DateOfExit IS NULL OR e.DateOfExit>=CONVERT(DATE,DATEADD(MINUTE,330,SYSUTCDATETIME())))))
        AND t.RevokedAtUtc IS NULL AND t.ExpiresAtUtc > SYSUTCDATETIME()
        AND (t.FamilyId = @FamilyId OR t.TokenHash = @TokenHash);
    IF @@ROWCOUNT <> 1 RETURN;
    EXEC auth.usp_User_GetAccess @UserId;
END;
GO

CREATE OR ALTER PROCEDURE auth.usp_Password_RequestReset
    @Email NVARCHAR(256), @TokenHash VARBINARY(32)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Separation_Expire;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Id INT, @Recipient NVARCHAR(256), @Now DATETIME2(3) = SYSUTCDATETIME();
        SELECT @Id = u.UserId, @Recipient = u.Email FROM auth.AppUser AS u WITH (UPDLOCK, HOLDLOCK)
        LEFT JOIN hr.Employee AS e ON e.EmployeeId = u.EmployeeId
        WHERE u.Email = @Email AND u.IsActive = 1 AND (u.EmployeeId IS NULL OR (e.IsDeleted = 0 AND (e.DateOfExit IS NULL OR e.DateOfExit>=CONVERT(DATE,DATEADD(MINUTE,330,SYSUTCDATETIME())))));
        IF @Id IS NOT NULL
        BEGIN
            UPDATE auth.PasswordResetToken SET ClosedAtUtc = @Now, ModifiedAtUtc = @Now
            WHERE UserId = @Id AND ClosedAtUtc IS NULL;
            INSERT auth.PasswordResetToken(UserId, TokenHash, ExpiresAtUtc)
            VALUES(@Id, @TokenHash, DATEADD(MINUTE, 30, @Now));
            INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
            VALUES(NULL, N'RequestReset', N'auth.AppUser', CONVERT(NVARCHAR(50), @Id));
        END;
        SELECT @Recipient;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO

CREATE OR ALTER PROCEDURE auth.usp_Password_Set
    @PasswordHash NVARCHAR(500), @ActorUserId INT = NULL,
    @VerifiedHash NVARCHAR(500) = NULL, @TokenHash VARBINARY(32) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Separation_Expire;
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Id INT = @ActorUserId, @Now DATETIME2(3);
        IF @Id IS NULL
            SELECT @Id = UserId FROM auth.PasswordResetToken WHERE TokenHash = @TokenHash;
        IF NOT EXISTS (SELECT 1 FROM auth.AppUser WITH (UPDLOCK, HOLDLOCK)
            WHERE UserId = @Id AND IsActive = 1 AND (@ActorUserId IS NULL OR PasswordHash = @VerifiedHash))
            THROW 50401, 'Invalid credentials.', 1;
        SET @Now = SYSUTCDATETIME();
        UPDATE auth.PasswordResetToken SET ClosedAtUtc = @Now, ModifiedAtUtc = @Now, ModifiedBy = @Id
        WHERE UserId = @Id AND ClosedAtUtc IS NULL
            AND (@ActorUserId IS NOT NULL OR (TokenHash = @TokenHash AND ExpiresAtUtc > @Now));
        IF @@ROWCOUNT = 0 AND @ActorUserId IS NULL THROW 50401, 'Invalid reset link.', 1;
        UPDATE auth.AppUser SET PasswordHash = @PasswordHash, FailedLoginCount = 0, LockoutEndUtc = NULL,
            ModifiedBy = @Id, ModifiedAtUtc = @Now WHERE UserId = @Id;
        UPDATE auth.RefreshToken SET RevokedAtUtc = @Now WHERE UserId = @Id AND RevokedAtUtc IS NULL;
        INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
        VALUES(@Id, IIF(@ActorUserId IS NULL, N'ResetPassword', N'ChangePassword'), N'auth.AppUser', CONVERT(NVARCHAR(50), @Id));
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO


CREATE OR ALTER PROCEDURE hr.usp_Separation_Save
    @ActorUserId INT,@Action VARCHAR(12),@Id INT=NULL,@RowVer BINARY(8)=NULL,@EmployeeId INT=NULL,
    @RequestDate DATE=NULL,@Proposed DATE=NULL,@LastDay DATE=NULL,@Note NVARCHAR(300)=NULL,
    @Recovery DECIMAL(18,2)=0,@Owners NVARCHAR(MAX)=NULL,@ItemId INT=NULL,@Name NVARCHAR(150)=NULL,@AssignedUserId INT=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC pay.usp_WriteGuard;
        DECLARE @Today DATE=DATEADD(MINUTE,330,SYSUTCDATETIME()),@Stage VARCHAR(12),@Days INT,@NoticeEnd DATE,
            @Self INT=(SELECT EmployeeId FROM auth.AppUser WHERE UserId=@ActorUserId AND IsActive=1),
            @Permission NVARCHAR(100)='Exit.Manage';
        IF @Action='Submit'
        BEGIN
            IF @EmployeeId IS NULL
            BEGIN
                SET @EmployeeId=@Self;
                SET @Permission='Exit.Request';
                SET @RequestDate=@Today;
            END;
            SET @RequestDate=ISNULL(@RequestDate,@Today);
            IF @EmployeeId IS NULL THROW 50403,'Employee link required.',1;
            EXEC auth.usp_Access_Require @ActorUserId,@Permission,@EmployeeId;
            IF NOT EXISTS(SELECT 1 FROM hr.Employee WITH(UPDLOCK,HOLDLOCK) WHERE EmployeeId=@EmployeeId AND DateOfJoining<=@RequestDate AND DateOfExit IS NULL)
                OR @RequestDate>@Today OR @Proposed IS NULL OR @Proposed<@RequestDate
                OR EXISTS(SELECT 1 FROM hr.ExitRequest WHERE EmployeeId=@EmployeeId AND Stage IN ('Submitted','Notice') AND ClosedAtUtc IS NULL)
                THROW 50409,'Check resignation dates and open requests.',1;
            SELECT TOP (1) @Days=p.NoticeDays FROM hr.ExitPolicy p JOIN hr.Employee e ON e.EmploymentType=p.EmploymentType
                WHERE e.EmployeeId=@EmployeeId AND p.EffectiveFrom<=@RequestDate ORDER BY p.EffectiveFrom DESC;
            IF @Days IS NULL THROW 50409,'Missing notice policy.',1;
            INSERT hr.ExitRequest(EmployeeId,RequestDate,ProposedLastWorkingDate,NoticeDays,CreatedBy)
                VALUES(@EmployeeId,@RequestDate,@Proposed,@Days,@ActorUserId);
            SET @Id=SCOPE_IDENTITY();
        END
        ELSE
        BEGIN
            SET @EmployeeId=NULL;
            SELECT @EmployeeId=EmployeeId,@Stage=Stage,@RequestDate=RequestDate,@Days=NoticeDays
            FROM hr.ExitRequest WITH(UPDLOCK,HOLDLOCK) WHERE ExitRequestId=@Id AND RowVer=@RowVer AND ClosedAtUtc IS NULL;
            IF @EmployeeId IS NULL THROW 50409,'Exit changed.',1;
            IF @Action='Complete' SET @Permission='Exit.Clear';
            IF @Action='Withdraw' AND @EmployeeId=@Self SET @Permission='Exit.Request';
            EXEC auth.usp_Access_Require @ActorUserId,@Permission,@EmployeeId;
            IF @Self=@EmployeeId AND @Action<>'Withdraw' THROW 50403,'Independent exit manager required.',1;
            IF @Action IN ('Withdraw','Reject') AND @Stage='Submitted'
                UPDATE hr.ExitRequest SET Stage=IIF(@Action='Withdraw','Withdrawn','Rejected'),DecisionNote=@Note WHERE ExitRequestId=@Id;
            ELSE IF @Action='Accept' AND @Stage='Submitted'
            BEGIN
                EXEC att.usp_Period_Guard;
                SET @NoticeEnd=DATEADD(DAY,@Days,@RequestDate);
                IF @LastDay IS NULL OR @LastDay<@RequestDate OR @Days IS NULL OR @Recovery<0
                    OR (@Recovery>0 AND (@LastDay>=@NoticeEnd OR NULLIF(TRIM(@Note),'') IS NULL))
                    THROW 50409,'Check notice period and recovery authority.',1;
                IF EXISTS(SELECT 1 FROM att.PeriodLock WHERE IsLocked=1 AND EOMONTH(MonthStart)>=@LastDay)
                    OR EXISTS(SELECT 1 FROM pay.RunMember WHERE EmployeeId=@EmployeeId AND MonthStart>@LastDay)
                    OR EXISTS(SELECT 1 FROM hr.EmploymentHistory WHERE EmployeeId=@EmployeeId AND EffectiveFrom>@LastDay)
                    OR EXISTS(SELECT 1 FROM lv.LeaveRequest WHERE EmployeeId=@EmployeeId AND Status IN ('Pending','Approved') AND ToDate>@LastDay)
                    THROW 50409,'Resolve later leave, assignments or locked periods first.',1;
                IF EXISTS(SELECT 1 FROM auth.AppUser u CROSS APPLY auth.ufn_Grants(u.UserId) g WHERE u.EmployeeId=@EmployeeId
                    AND g.Code IN ('Role.Manage','User.Manage')) THROW 50409,'Transfer administrator responsibilities before exit.',1;
                IF EXISTS(SELECT 1 FROM hr.Employee WHERE ManagerId=@EmployeeId AND IsDeleted=0 AND (DateOfExit IS NULL OR DateOfExit>@LastDay))
                    THROW 50409,'Reassign direct reports before accepting.',1;
                SELECT Name,AssignedUserId INTO #Checklist FROM OPENJSON(@Owners) WITH(Name NVARCHAR(150),AssignedUserId INT);
                IF (SELECT COUNT(*) FROM #Checklist) NOT BETWEEN 1 AND 100 OR EXISTS(SELECT 1 FROM #Checklist c
                    WHERE NULLIF(TRIM(c.Name),'') IS NULL OR NOT EXISTS(SELECT 1 FROM hr.ufn_EmployeeScope(c.AssignedUserId,'Exit.Clear')
                    WHERE EmployeeId=@EmployeeId) OR EXISTS(SELECT 1 FROM auth.AppUser WHERE UserId=c.AssignedUserId AND EmployeeId=@EmployeeId))
                    OR EXISTS(SELECT Name FROM #Checklist GROUP BY Name HAVING COUNT(*)>1)
                    THROW 50409,'Select eligible clearance owners.',1;
                UPDATE hr.Employee SET DateOfExit=@LastDay,ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME()
                    WHERE EmployeeId=@EmployeeId AND DateOfExit IS NULL;
                IF @@ROWCOUNT<>1 THROW 50409,'Exit already recorded.',1;
                UPDATE hr.ExitRequest SET Stage='Notice',LastWorkingDate=@LastDay,NoticeRecovery=@Recovery,DecisionNote=@Note WHERE ExitRequestId=@Id;
                INSERT hr.ClearanceItem(ExitRequestId,Name,AssignedUserId,CreatedBy)
                    SELECT @Id,Name,AssignedUserId,@ActorUserId FROM #Checklist;
                INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) SELECT @ActorUserId,'Create','hr.ClearanceItem',ClearanceItemId
                    FROM hr.ClearanceItem WHERE ExitRequestId=@Id;
                INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'LastDay','hr.Employee',@EmployeeId);
                EXEC auth.usp_Separation_Expire;
            END
            ELSE IF @Action IN ('Complete','Assign','Add') AND @Stage='Notice'
            BEGIN
                IF EXISTS(SELECT 1 FROM pay.FinalSettlement WHERE ExitRequestId=@Id AND Stage<>'Withdrawn')
                    THROW 50409,'Settlement already prepared.',1;
                IF @Action<>'Complete' AND (NOT EXISTS(SELECT 1 FROM hr.ufn_EmployeeScope(@AssignedUserId,'Exit.Clear') WHERE EmployeeId=@EmployeeId)
                    OR EXISTS(SELECT 1 FROM auth.AppUser WHERE UserId=@AssignedUserId AND EmployeeId=@EmployeeId))
                    THROW 50409,'Select eligible clearance owners.',1;
                IF @Action='Add'
                BEGIN
                    IF NULLIF(TRIM(@Name),'') IS NULL OR (SELECT COUNT(*) FROM hr.ClearanceItem WHERE ExitRequestId=@Id)>=100
                        THROW 50409,'Check clearance item.',1;
                    INSERT hr.ClearanceItem(ExitRequestId,Name,AssignedUserId,CreatedBy) VALUES(@Id,@Name,@AssignedUserId,@ActorUserId);
                    SET @ItemId=SCOPE_IDENTITY();
                END
                ELSE
                BEGIN
                    IF @Action='Complete' AND NOT EXISTS(SELECT 1 FROM hr.ClearanceItem WHERE ClearanceItemId=@ItemId
                        AND ExitRequestId=@Id AND AssignedUserId=@ActorUserId) THROW 50403,'Only the assignee can clear.',1;
                    UPDATE hr.ClearanceItem SET AssignedUserId=IIF(@Action='Assign',@AssignedUserId,AssignedUserId),
                        CompletedAtUtc=IIF(@Action='Complete',SYSUTCDATETIME(),NULL),Remarks=@Note,ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME()
                    WHERE ClearanceItemId=@ItemId AND ExitRequestId=@Id AND CompletedAtUtc IS NULL;
                    IF @@ROWCOUNT<>1 THROW 50409,'Clearance changed.',1;
                END;
                INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,@Action,'hr.ClearanceItem',@ItemId);
            END
            ELSE IF @Action='Close' AND @Stage='Notice'
            BEGIN
                SELECT @LastDay=LastWorkingDate FROM hr.ExitRequest WHERE ExitRequestId=@Id;
                IF @Today<=@LastDay OR NULLIF(TRIM(@Note),'') IS NULL
                    OR EXISTS(SELECT 1 FROM hr.ClearanceItem WHERE ExitRequestId=@Id AND CompletedAtUtc IS NULL)
                    OR NOT EXISTS(SELECT 1 FROM pay.FinalSettlement WHERE ExitRequestId=@Id AND Stage='Published')
                    THROW 50409,'Complete clearance and publish settlement before closing.',1;
            UPDATE hr.ExitRequest SET Stage='Closed',ClosingReference=@Note,ClosedAtUtc=SYSUTCDATETIME() WHERE ExitRequestId=@Id;
                UPDATE hr.EmploymentHistory SET EndedOn=@LastDay,ModifiedBy=@ActorUserId,ModifiedAtUtc=SYSUTCDATETIME()
                    WHERE EmploymentHistoryId=(SELECT TOP(1) EmploymentHistoryId FROM hr.EmploymentHistory
                        WHERE EmployeeId=@EmployeeId ORDER BY EffectiveFrom DESC,EmploymentHistoryId DESC);
                INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) SELECT @ActorUserId,'End','hr.EmploymentHistory',EmploymentHistoryId
                    FROM hr.EmploymentHistory WHERE EmployeeId=@EmployeeId AND EndedOn=@LastDay;
                EXEC auth.usp_Separation_Expire;
            END
            ELSE THROW 50409,'Invalid exit transition.',1;
            UPDATE hr.ExitRequest SET ModifiedAtUtc=SYSUTCDATETIME(),ModifiedBy=@ActorUserId WHERE ExitRequestId=@Id;
        END;
        INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,@Action,'hr.ExitRequest',@Id);
        SELECT ExitRequestId,RowVer FROM hr.ExitRequest WHERE ExitRequestId=@Id;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO
