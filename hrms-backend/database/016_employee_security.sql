SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
CREATE OR ALTER PROCEDURE hr.usp_EmployeeIdentity_Update
    @ActorUserId INT, @EmployeeId INT, @RowVer BINARY(8), @Gender CHAR(1), @DateOfBirth DATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC auth.usp_Access_Require @ActorUserId, N'Identity.Manage', @EmployeeId;
        IF @DateOfBirth IS NULL OR @Gender NOT IN ('M','F','O')
            OR EXISTS (SELECT 1 FROM hr.Employee WHERE EmployeeId = @EmployeeId AND DateOfJoining <= @DateOfBirth)
            THROW 50409, 'Invalid identity details.', 1;
        UPDATE hr.Employee SET Gender = @Gender, DateOfBirth = @DateOfBirth,
            ModifiedBy = @ActorUserId, ModifiedAtUtc = SYSUTCDATETIME()
        WHERE EmployeeId = @EmployeeId AND RowVer = @RowVer AND IsDeleted = 0;
        IF @@ROWCOUNT = 0 THROW 50409, 'Record changed. Reload and retry.', 1;
        INSERT audit.AuditLog(UserId, Action, EntityName, EntityId)
        VALUES(@ActorUserId, N'Update', N'hr.EmployeeIdentity', CONVERT(NVARCHAR(50), @EmployeeId));
        SELECT EmployeeId, RowVer FROM hr.Employee WHERE EmployeeId = @EmployeeId;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH
END;
GO
