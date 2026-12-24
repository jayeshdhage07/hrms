-- Only read synthetic identifiers used for the application service calls.
CREATE PROCEDURE #DemoExitRoster
AS
BEGIN
    SET NOCOUNT ON;
    IF DB_NAME()<>'HRMS_Dev' OR @@TRANCOUNT=0 OR APPLOCK_MODE('public','HRMS.Demo.PayrollExit.v1','Transaction')<>'Exclusive'
        THROW 51038,'Demo transaction required.',1;
    SELECT CONVERT(INT,RIGHT(e.EmployeeCode,3)) AS Number,e.EmployeeId AS Id,e.LocationId,e.DepartmentId,
        e.DesignationId,s.ShiftId,t.LeaveTypeId
    FROM hr.Employee e CROSS JOIN org.Shift s CROSS JOIN lv.LeaveType t
    WHERE e.EmployeeCode LIKE 'EMP[0-9][0-9][0-9]' AND s.Code='SH1' AND t.Code='DEMO-EL'
    ORDER BY e.EmployeeCode;
END;
