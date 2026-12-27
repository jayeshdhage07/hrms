export const DATA_SCOPES = ['Own', 'Team', 'All'] as const;
export type DataScope = (typeof DATA_SCOPES)[number];

export const EMPLOYMENT_TYPES = ['Permanent', 'FixedTerm', 'Intern', 'Contract'] as const;
export type EmploymentType = (typeof EMPLOYMENT_TYPES)[number];

export const GENDERS = ['M', 'F', 'O'] as const;
export type Gender = (typeof GENDERS)[number];

export const PUNCH_DIRECTIONS = ['IN', 'OUT'] as const;
export type PunchDirection = (typeof PUNCH_DIRECTIONS)[number];

export const LEAVE_FREQUENCIES = ['Manual', 'Monthly', 'Yearly'] as const;
export type LeaveFrequency = (typeof LEAVE_FREQUENCIES)[number];

export const LEAVE_PORTIONS = ['Full', 'AM', 'PM'] as const;
export type LeavePortion = (typeof LEAVE_PORTIONS)[number];

export const REQUEST_STATUSES = ['Pending', 'Approved', 'Rejected', 'Cancelled'] as const;
export type RequestStatus = (typeof REQUEST_STATUSES)[number];

export const SALARY_COMPONENT_KINDS = ['Wage', 'Excluded', 'Other', 'Reimbursement', 'Deduction'] as const;
export type SalaryComponentKind = (typeof SALARY_COMPONENT_KINDS)[number];

export const PF_MODES = ['Capped', 'Actual', 'Excluded'] as const;
export type PfMode = (typeof PF_MODES)[number];

export const ESI_MODES = ['Assess', 'Continue', 'Excluded'] as const;
export type EsiMode = (typeof ESI_MODES)[number];

export const TAX_REGIMES = ['New', 'Old'] as const;
export type TaxRegime = (typeof TAX_REGIMES)[number];

export const TAX_DECLARATION_STATUSES = ['Submitted', 'Verified', 'Rejected', 'Superseded'] as const;
export type TaxDeclarationStatus = (typeof TAX_DECLARATION_STATUSES)[number];

export const PAYROLL_STATES = ['Draft', 'Calculated', 'Approved', 'Locked'] as const;
export type PayrollState = (typeof PAYROLL_STATES)[number];

export const WITHDRAWAL_REASONS = ['Attendance', 'Salary', 'Tax', 'Other'] as const;
export type WithdrawalReason = (typeof WITHDRAWAL_REASONS)[number];

export const EXIT_STAGES = ['Submitted', 'Notice', 'Rejected', 'Withdrawn', 'Closed'] as const;
export type ExitStage = (typeof EXIT_STAGES)[number];

export const SETTLEMENT_STAGES = ['Calculated', 'Withdrawn', 'Locked', 'Published'] as const;
export type SettlementStage = (typeof SETTLEMENT_STAGES)[number];

export const PRIVACY_KINDS = [
  'Access', 'Correction', 'Erasure', 'Nomination', 'Grievance',
  'Notice', 'Consent', 'Withdrawal', 'Incident', 'Retention',
] as const;
export type PrivacyKind = (typeof PRIVACY_KINDS)[number];

export const PRIVACY_STAGES = ['Recorded', 'Open', 'Review', 'Hold', 'Completed', 'Declined'] as const;
export type PrivacyStage = (typeof PRIVACY_STAGES)[number];

export const PRIVACY_RECORD_GROUPS = ['Workforce', 'Documents', 'Payroll', 'Attendance', 'Security', 'Privacy'] as const;
export type PrivacyRecordGroup = (typeof PRIVACY_RECORD_GROUPS)[number];

export const REGISTER_KINDS = ['PF', 'ESI', 'PT', 'LWF', 'Form138', 'Form130'] as const;
export type RegisterKind = (typeof REGISTER_KINDS)[number];

export const REPORT_KINDS = ['headcount', 'attrition', 'attendance', 'payroll'] as const;
export type ReportKind = (typeof REPORT_KINDS)[number];
