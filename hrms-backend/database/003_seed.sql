/* 003 Seed: roles, permissions, statutory rates. Idempotent.
   Verify every rate against docs/COMPLIANCE-IN-MH.md and your consultant before real payroll.
   No users here: the API creates the first SuperAdmin. Income tax is seeded in the payroll phase. */
SET QUOTED_IDENTIFIER ON;
SET NOCOUNT ON;
GO
INSERT INTO auth.Role (Name)
SELECT v.Name
FROM (VALUES (N'SuperAdmin'), (N'HRAdmin'), (N'PayrollAdmin'), (N'Manager'), (N'Employee')) AS v (Name)
WHERE NOT EXISTS (SELECT 1 FROM auth.Role AS r WHERE r.Name = v.Name);

INSERT INTO auth.Permission (Code)
SELECT v.Code
FROM (VALUES (N'Employee.Read.All'), (N'Employee.Read.Team'), (N'Employee.Write'),
             (N'Leave.Apply'), (N'Leave.Approve'), (N'Attendance.Manage'),
             (N'Payroll.Prepare'), (N'Payroll.Approve'), (N'Role.Manage'), (N'Audit.Read')) AS v (Code)
WHERE NOT EXISTS (SELECT 1 FROM auth.Permission AS p WHERE p.Code = v.Code);

INSERT INTO auth.RolePermission (RoleId, PermissionId)
SELECT r.RoleId, p.PermissionId
FROM (VALUES
        (N'SuperAdmin', N'Role.Manage'), (N'SuperAdmin', N'Audit.Read'),
        (N'SuperAdmin', N'Employee.Read.All'), (N'SuperAdmin', N'Employee.Write'),
        (N'HRAdmin', N'Employee.Read.All'), (N'HRAdmin', N'Employee.Write'),
        (N'HRAdmin', N'Attendance.Manage'), (N'HRAdmin', N'Leave.Approve'),
        (N'PayrollAdmin', N'Employee.Read.All'), (N'PayrollAdmin', N'Payroll.Prepare'),
        (N'PayrollAdmin', N'Payroll.Approve'),
        (N'Manager', N'Employee.Read.Team'), (N'Manager', N'Leave.Approve'), (N'Manager', N'Leave.Apply'),
        (N'Employee', N'Leave.Apply')
     ) AS v (RoleName, PermissionCode)
JOIN auth.Role AS r ON r.Name = v.RoleName
JOIN auth.Permission AS p ON p.Code = v.PermissionCode
WHERE NOT EXISTS (SELECT 1 FROM auth.RolePermission AS rp
                  WHERE rp.RoleId = r.RoleId AND rp.PermissionId = p.PermissionId);
GO
INSERT INTO pay.StatutoryRate (RuleCode, StateCode, Gender, SlabFrom, SlabTo, ApplicableMonth,
    EmployeeAmount, EmployerAmount, EmployeePercent, EmployerPercent, WageCeiling, EffectiveFrom, EffectiveTo)
SELECT v.RuleCode, v.StateCode, v.Gender, v.SlabFrom, v.SlabTo, v.ApplicableMonth,
       v.EmployeeAmount, v.EmployerAmount, v.EmployeePercent, v.EmployerPercent,
       v.WageCeiling, v.EffectiveFrom, v.EffectiveTo
FROM (VALUES
    -- Professional Tax, Maharashtra. A month-specific row (February) overrides the general row.
    ('PT', 'MH', 'M', 0.00,     7500.00,  NULL, 0.00,   NULL, NULL, NULL, NULL, CAST('2023-04-01' AS DATE), CAST(NULL AS DATE)),
    ('PT', 'MH', 'M', 7500.01,  10000.00, NULL, 175.00, NULL, NULL, NULL, NULL, '2023-04-01', NULL),
    ('PT', 'MH', 'M', 10000.01, NULL,     NULL, 200.00, NULL, NULL, NULL, NULL, '2023-04-01', NULL),
    ('PT', 'MH', 'M', 10000.01, NULL,     2,    300.00, NULL, NULL, NULL, NULL, '2023-04-01', NULL),
    ('PT', 'MH', 'F', 0.00,     25000.00, NULL, 0.00,   NULL, NULL, NULL, NULL, '2023-04-01', NULL),
    ('PT', 'MH', 'F', 25000.01, NULL,     NULL, 200.00, NULL, NULL, NULL, NULL, '2023-04-01', NULL),
    ('PT', 'MH', 'F', 25000.01, NULL,     2,    300.00, NULL, NULL, NULL, NULL, '2023-04-01', NULL),
    -- Labour Welfare Fund, Maharashtra (June and December)
    ('LWF', 'MH', NULL, 0.00, NULL, 6,  25.00, 75.00, NULL, NULL, NULL, '2024-04-01', NULL),
    ('LWF', 'MH', NULL, 0.00, NULL, 12, 25.00, 75.00, NULL, NULL, NULL, '2024-04-01', NULL),
    -- PF (employer 12% includes EPS 8.33%). September 2026 split needs confirmation.
    ('PF', NULL, NULL, 0.00, NULL, NULL, NULL, NULL, 12.0000, 12.0000, 15000.00, '2014-09-01', '2026-09-16'),
    ('PF', NULL, NULL, 0.00, NULL, NULL, NULL, NULL, 12.0000, 12.0000, 25000.00, '2026-09-17', NULL),
    -- ESI (ceiling is the coverage limit)
    ('ESI', NULL, NULL, 0.00, NULL, NULL, NULL, NULL, 0.7500, 3.2500, 21000.00, '2019-07-01', NULL)
) AS v (RuleCode, StateCode, Gender, SlabFrom, SlabTo, ApplicableMonth, EmployeeAmount, EmployerAmount,
        EmployeePercent, EmployerPercent, WageCeiling, EffectiveFrom, EffectiveTo)
WHERE NOT EXISTS (
    SELECT 1 FROM pay.StatutoryRate AS s
    WHERE s.RuleCode = v.RuleCode
      AND ISNULL(s.StateCode, '') = ISNULL(v.StateCode, '')
      AND ISNULL(s.Gender, '') = ISNULL(v.Gender, '')
      AND s.SlabFrom = v.SlabFrom
      AND ISNULL(s.ApplicableMonth, 0) = ISNULL(v.ApplicableMonth, 0)
      AND s.EffectiveFrom = v.EffectiveFrom);
GO
