namespace Hrms.Domain;

public enum DataScope { Own, Team, All }
public enum EmploymentType { Permanent, FixedTerm, Intern, Contract }
public enum Gender { M, F, O }
public enum PunchDirection { IN, OUT }
public enum LeaveFrequency { Manual, Monthly, Yearly }
public enum LeavePortion { Full, AM, PM }
public enum RequestStatus { Pending, Approved, Rejected, Cancelled }
public enum SalaryComponentKind { Wage, Excluded, Other, Reimbursement, Deduction }
public enum PfMode { Capped, Actual, Excluded }
public enum EsiMode { Assess, Continue, Excluded }
public enum TaxRegime { New, Old }
public enum TaxDeclarationStatus { Submitted, Verified, Rejected, Superseded }
public enum PayrollState { Draft, Calculated, Approved, Locked }
public enum WithdrawalReason { Attendance, Salary, Tax, Other }
public enum ExitStage { Submitted, Notice, Rejected, Withdrawn, Closed }
public enum SettlementStage { Calculated, Withdrawn, Locked, Published }
public enum PrivacyKind { Access, Correction, Erasure, Nomination, Grievance, Notice, Consent, Withdrawal, Incident, Retention }
public enum PrivacyStage { Recorded, Open, Review, Hold, Completed, Declined }
public enum PrivacyRecordGroup { Workforce, Documents, Payroll, Attendance, Security, Privacy }
public enum RegisterKind { PF, ESI, PT, LWF, Form138, Form130 }
public enum ReportKind { Headcount, Attrition, Attendance, Payroll }

public static class DomainEnum
{
    // Exact ordinal match prevents numeric strings (e.g. "0"), casing drift, or whitespace bypassing validation.
    public static bool IsDefined<TEnum>(string? value) where TEnum : struct, Enum =>
        value is { Length: > 0 } &&
        Enum.TryParse<TEnum>(value, ignoreCase: false, out var parsed) &&
        Enum.IsDefined(parsed) &&
        string.Equals(parsed.ToString(), value, StringComparison.Ordinal);
}
