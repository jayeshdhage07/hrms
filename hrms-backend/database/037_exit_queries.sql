SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE hr.usp_Separation_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Id INT=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Exit.Read', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;


    SELECT x.ExitRequestId AS Id, e.EmployeeId, e.EmployeeCode, x.RequestDate, x.ProposedLastWorkingDate AS Proposed, x.LastWorkingDate AS LastDay, x.NoticeDays, DATEADD(DAY,x.NoticeDays,x.RequestDate) AS NoticeEnd, x.Stage, c.Pending, s.FinalSettlementId AS SettlementId, s.Stage AS SettlementStage, CONVERT(BIT,IIF(u.EmployeeId=e.EmployeeId,1,0)) AS IsSelf, x.RowVer, ROW_NUMBER() OVER (ORDER BY x.ExitRequestId DESC) AS Seq
    INTO #Rows
    FROM hr.ExitRequest x JOIN hr.Employee e ON e.EmployeeId=x.EmployeeId
    JOIN hr.ufn_EmployeeScope(@ActorUserId,'Exit.Read') g ON g.EmployeeId=e.EmployeeId
    JOIN auth.AppUser u ON u.UserId=@ActorUserId
    LEFT JOIN pay.FinalSettlement s ON s.ExitRequestId=x.ExitRequestId AND s.Stage<>'Withdrawn'
    CROSS APPLY (SELECT COUNT(*) Pending FROM hr.ClearanceItem WHERE ExitRequestId=x.ExitRequestId AND CompletedAtUtc IS NULL) c
    WHERE (@Id IS NULL OR x.ExitRequestId=@Id)
     AND (@Search IS NULL OR CHARINDEX(@Search,e.EmployeeCode+' '+x.Stage)>0);
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Read','hr.usp_Separation_Page',@PageNumber);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, EmployeeId, EmployeeCode, RequestDate, Proposed, LastDay, NoticeDays, NoticeEnd, Stage, Pending, SettlementId, SettlementStage, IsSelf, RowVer
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_Checklist_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Exit.Read', @List=1;
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;


    SELECT c.ClearanceItemId AS Id, c.Name, c.AssignedUserId, CONVERT(BIT,IIF(c.AssignedUserId=@ActorUserId,1,0)) AS AssignedToMe, c.CompletedAtUtc, CASE WHEN c.AssignedUserId=@ActorUserId OR EXISTS(SELECT 1 FROM hr.ufn_EmployeeScope(@ActorUserId,'Exit.Manage') WHERE EmployeeId=x.EmployeeId) THEN c.Remarks END AS Remarks, ROW_NUMBER() OVER (ORDER BY c.ClearanceItemId) AS Seq
    INTO #Rows
    FROM hr.ClearanceItem c JOIN hr.ExitRequest x ON x.ExitRequestId=c.ExitRequestId
    JOIN hr.ufn_EmployeeScope(@ActorUserId,'Exit.Read') g ON g.EmployeeId=x.EmployeeId
    WHERE c.ExitRequestId=@Id
     AND (@Search IS NULL OR CHARINDEX(@Search,c.Name)>0);
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Read','hr.usp_Checklist_Page',@PageNumber);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, Name, AssignedUserId, AssignedToMe, CompletedAtUtc, Remarks
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_Owner_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL, @Id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Exit.Manage';
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;


    SELECT u.UserId AS Id, ISNULL(e.EmployeeCode,CONCAT('Account #',u.UserId)) AS Name, ROW_NUMBER() OVER (ORDER BY u.UserId) AS Seq
    INTO #Rows
    FROM auth.AppUser u LEFT JOIN hr.Employee e ON e.EmployeeId=u.EmployeeId
    JOIN hr.ExitRequest x ON x.ExitRequestId=@Id JOIN hr.ufn_EmployeeScope(@ActorUserId,'Exit.Manage') g ON g.EmployeeId=x.EmployeeId
    CROSS APPLY hr.ufn_EmployeeScope(u.UserId,'Exit.Clear') s WHERE u.IsActive=1 AND s.EmployeeId=x.EmployeeId
    AND ISNULL(u.EmployeeId,0)<>x.EmployeeId
     AND (@Search IS NULL OR CHARINDEX(@Search,CONCAT(e.EmployeeCode,' ',u.UserId))>0);
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Read','hr.usp_Owner_Page',@PageNumber);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, Name
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_ExitPolicy_Page
    @ActorUserId INT, @PageNumber INT=1, @PageSize INT=20, @Search NVARCHAR(100)=NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC auth.usp_Access_Require @ActorUserId, N'Exit.Manage';
    IF @PageSize NOT BETWEEN 1 AND 100 OR @PageNumber<1 THROW 50409, 'Invalid page.', 1;


    SELECT p.ExitPolicyId AS Id, p.EmploymentType, p.EffectiveFrom, p.NoticeDays, t.Code AS EarnedLeave, p.Divisor, ROW_NUMBER() OVER (ORDER BY p.EffectiveFrom DESC,p.ExitPolicyId DESC) AS Seq
    INTO #Rows
    FROM hr.ExitPolicy p LEFT JOIN lv.LeaveType t ON p.EarnedLeaveId=t.LeaveTypeId WHERE 1=1
     AND (@Search IS NULL OR CHARINDEX(@Search,p.EmploymentType)>0);
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Read','hr.usp_ExitPolicy_Page',@PageNumber);
    SELECT COUNT(*) FROM #Rows;
    SELECT Id, EmploymentType, EffectiveFrom, NoticeDays, EarnedLeave, Divisor
    FROM #Rows ORDER BY Seq OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE pay.usp_Final_Read @ActorUserId INT,@Id INT,@Statement BIT=0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @EmployeeId INT,@Stage VARCHAR(12);
    SELECT @EmployeeId=x.EmployeeId,@Stage=s.Stage FROM pay.FinalSettlement s
    JOIN hr.ExitRequest x ON x.ExitRequestId=s.ExitRequestId WHERE s.FinalSettlementId=@Id;
    IF @EmployeeId IS NULL THROW 50404,'No settlement.',1;
    EXEC auth.usp_Access_Require @ActorUserId,'Settlement.Read',@EmployeeId;
    IF (@Statement=1 OR NOT EXISTS(SELECT 1 FROM auth.ufn_Grants(@ActorUserId)
        WHERE Code='Settlement.Read' AND DataScope='All')) AND @Stage<>'Published' THROW 50404,'Not published.',1;
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,IIF(@Statement=1,'Download','Read'),'pay.FinalSettlement',@Id);
    SELECT s.FinalSettlementId Id,s.Stage,s.Result,s.RowVer,
        CONVERT(BIT,IIF(EXISTS(SELECT 1 FROM pay.FinalSettlement p WHERE p.ExitRequestId=s.ExitRequestId
            AND p.CreatedBy=@ActorUserId),1,0)) IsMaker
    FROM pay.FinalSettlement s WHERE s.FinalSettlementId=@Id;
END;
GO
