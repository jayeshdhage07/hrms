SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
DECLARE @Grants TABLE(RoleName NVARCHAR(50),Code NVARCHAR(100),DataScope VARCHAR(4));
INSERT @Grants VALUES ('SuperAdmin','Privacy.Manage','All');
INSERT INTO auth.Permission (Code)
SELECT DISTINCT g.Code FROM @Grants AS g
WHERE NOT EXISTS (SELECT 1 FROM auth.Permission AS p WHERE p.Code = g.Code);

INSERT INTO auth.RolePermission (RoleId, PermissionId)
SELECT DISTINCT r.RoleId, p.PermissionId
FROM @Grants AS g
JOIN auth.Role AS r ON r.Name = g.RoleName
JOIN auth.Permission AS p ON p.Code = g.Code
WHERE NOT EXISTS (SELECT 1 FROM auth.RolePermission AS rp
    WHERE rp.RoleId = r.RoleId AND rp.PermissionId = p.PermissionId);

INSERT INTO auth.RolePermissionScope (RoleId, PermissionId, DataScope)
SELECT r.RoleId, p.PermissionId, g.DataScope
FROM @Grants AS g
JOIN auth.Role AS r ON r.Name = g.RoleName
JOIN auth.Permission AS p ON p.Code = g.Code
WHERE NOT EXISTS (SELECT 1 FROM auth.RolePermissionScope AS s
    WHERE s.RoleId = r.RoleId AND s.PermissionId = p.PermissionId AND s.DataScope = g.DataScope);

GO
-- Details and evidence are exchanged via the verified privacy contact. Never store them in the audit log.
IF OBJECT_ID('hr.PrivacyCase','U') IS NULL
BEGIN
    CREATE TABLE hr.PrivacyCase (
        CaseId INT IDENTITY PRIMARY KEY,
        UserId INT NOT NULL REFERENCES auth.AppUser(UserId),
        Kind VARCHAR(24) NOT NULL CHECK (Kind IN ('Access','Correction','Erasure','Nomination','Grievance',
            'Notice','Consent','Withdrawal','Incident','Retention')),
        PolicyVersion NVARCHAR(80) NOT NULL,
        Purpose NVARCHAR(250) NULL,
        Stage VARCHAR(16) NOT NULL CHECK (Stage IN ('Recorded','Open','Review','Hold','Completed','Declined')),
        DueDate DATE NULL,
        CreatedAtUtc DATETIME2(3) NOT NULL DEFAULT SYSUTCDATETIME(),
        UpdatedAtUtc DATETIME2(3) NULL, UpdatedBy INT NULL REFERENCES auth.AppUser(UserId),
        RowVer ROWVERSION NOT NULL
    );
    CREATE INDEX IX_PrivacyCase_User ON hr.PrivacyCase(UserId,CaseId DESC);
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_Privacy_Open
    @ActorUserId INT,@Kind VARCHAR(24),@PolicyVersion NVARCHAR(80),@Purpose NVARCHAR(250),@DueDate DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRANSACTION;
    IF NOT EXISTS(SELECT 1 FROM auth.AppUser WITH(HOLDLOCK) WHERE UserId=@ActorUserId AND IsActive=1)
        THROW 50403,'Forbidden.',1;
    IF @Kind IN ('Incident','Retention') EXEC auth.usp_Access_Require @ActorUserId,'Privacy.Manage';
    IF @Kind='Retention' AND (@DueDate IS NULL OR @Purpose IS NULL) OR @Kind='Consent' AND @Purpose IS NULL
        THROW 50409,'Missing policy.',1;
    INSERT hr.PrivacyCase(UserId,Kind,PolicyVersion,Purpose,Stage,DueDate)
        VALUES(@ActorUserId,@Kind,@PolicyVersion,@Purpose,IIF(@Kind IN ('Notice','Consent'),'Recorded','Open'),@DueDate);
    DECLARE @Id INT=SCOPE_IDENTITY();
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,'Create','hr.PrivacyCase',@Id);
    COMMIT TRANSACTION;
    SELECT @Id;
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_Privacy_Page
    @ActorUserId INT,@Queue BIT,@PageNumber INT,@PageSize INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @PageNumber<1 OR @PageSize NOT BETWEEN 1 AND 100 THROW 50409,'Invalid page.',1;
    IF @Queue=1 EXEC auth.usp_Access_Require @ActorUserId,'Privacy.Manage';
    IF NOT EXISTS(SELECT 1 FROM auth.AppUser WHERE UserId=@ActorUserId AND IsActive=1)
        THROW 50403,'Forbidden.',1;
    INSERT audit.AuditLog(UserId,Action,EntityName) VALUES(@ActorUserId,'Read',IIF(@Queue=1,'Privacy.Queue','Privacy.Self'));
    SELECT COUNT(*) FROM hr.PrivacyCase WHERE @Queue=1 OR UserId=@ActorUserId;
    SELECT CaseId,UserId,Kind,PolicyVersion,Purpose,Stage,DueDate,CreatedAtUtc,RowVer FROM hr.PrivacyCase
    WHERE @Queue=1 OR UserId=@ActorUserId
    ORDER BY CaseId DESC OFFSET (CONVERT(BIGINT,@PageNumber)-1)*@PageSize ROWS FETCH NEXT @PageSize ROWS ONLY;
END;
GO
CREATE OR ALTER PROCEDURE hr.usp_Privacy_Decide
    @ActorUserId INT,@Id INT,@RowVer BINARY(8),@Stage VARCHAR(16)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRANSACTION;
    EXEC auth.usp_Access_Require @ActorUserId,'Privacy.Manage';
    UPDATE hr.PrivacyCase SET Stage=@Stage,UpdatedAtUtc=SYSUTCDATETIME(),UpdatedBy=@ActorUserId
    WHERE CaseId=@Id AND RowVer=@RowVer AND (UserId<>@ActorUserId OR Kind IN ('Incident','Retention'))
      AND ((Stage IN ('Open','Hold') AND @Stage='Review')
        OR (Stage IN ('Open','Review') AND @Stage='Hold' AND Kind IN ('Erasure','Retention'))
        OR (Stage='Review' AND @Stage IN ('Completed','Declined')
          AND (Kind<>'Retention' OR @Stage='Declined' OR DueDate<=CONVERT(DATE,DATEADD(MINUTE,330,SYSUTCDATETIME())))));
    IF @@ROWCOUNT<>1 THROW 50409,'Invalid or stale privacy decision.',1;
    INSERT audit.AuditLog(UserId,Action,EntityName,EntityId) VALUES(@ActorUserId,@Stage,'hr.PrivacyCase',@Id);
    COMMIT TRANSACTION;
END;
GO
GRANT EXECUTE ON OBJECT::hr.usp_Privacy_Open TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_Privacy_Page TO app_executor;
GRANT EXECUTE ON OBJECT::hr.usp_Privacy_Decide TO app_executor;
GO
