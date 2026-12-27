using Hrms.Domain;

namespace Hrms.UnitTests;

public sealed class EnumTests
{
    [Fact]
    public void Domain_enums_match_sql_contracts_exactly()
    {
        Assert.Equal(["Own", "Team", "All"], Enum.GetNames<DataScope>());
        Assert.Equal(["Permanent", "FixedTerm", "Intern", "Contract"], Enum.GetNames<EmploymentType>());
        Assert.Equal(["M", "F", "O"], Enum.GetNames<Gender>());
        Assert.Equal(["IN", "OUT"], Enum.GetNames<PunchDirection>());
        Assert.Equal(["Manual", "Monthly", "Yearly"], Enum.GetNames<LeaveFrequency>());
        Assert.Equal(["Full", "AM", "PM"], Enum.GetNames<LeavePortion>());
        Assert.Equal(["Pending", "Approved", "Rejected", "Cancelled"], Enum.GetNames<RequestStatus>());
        Assert.Equal(["Wage", "Excluded", "Other", "Reimbursement", "Deduction"], Enum.GetNames<SalaryComponentKind>());
        Assert.Equal(["Capped", "Actual", "Excluded"], Enum.GetNames<PfMode>());
        Assert.Equal(["Assess", "Continue", "Excluded"], Enum.GetNames<EsiMode>());
        Assert.Equal(["New", "Old"], Enum.GetNames<TaxRegime>());
        Assert.Equal(["Submitted", "Verified", "Rejected", "Superseded"], Enum.GetNames<TaxDeclarationStatus>());
        Assert.Equal(["Draft", "Calculated", "Approved", "Locked"], Enum.GetNames<PayrollState>());
        Assert.Equal(["Attendance", "Salary", "Tax", "Other"], Enum.GetNames<WithdrawalReason>());
        Assert.Equal(["Submitted", "Notice", "Rejected", "Withdrawn", "Closed"], Enum.GetNames<ExitStage>());
        Assert.Equal(["Calculated", "Withdrawn", "Locked", "Published"], Enum.GetNames<SettlementStage>());
        Assert.Equal(["Access", "Correction", "Erasure", "Nomination", "Grievance", "Notice", "Consent", "Withdrawal", "Incident", "Retention"],
            Enum.GetNames<PrivacyKind>());
        Assert.Equal(["Recorded", "Open", "Review", "Hold", "Completed", "Declined"], Enum.GetNames<PrivacyStage>());
        Assert.Equal(["Workforce", "Documents", "Payroll", "Attendance", "Security", "Privacy"], Enum.GetNames<PrivacyRecordGroup>());
        Assert.Equal(["PF", "ESI", "PT", "LWF", "Form138", "Form130"], Enum.GetNames<RegisterKind>());
        Assert.Equal(["Headcount", "Attrition", "Attendance", "Payroll"], Enum.GetNames<ReportKind>());
    }

    [Theory]
    [InlineData(null, false)]
    [InlineData("", false)]
    [InlineData("0", false)]
    [InlineData("1", false)]
    [InlineData("all", false)]
    [InlineData("ALL", false)]
    [InlineData(" All", false)]
    [InlineData("All ", false)]
    [InlineData("Own,Team", false)]
    [InlineData("Invalid", false)]
    [InlineData("Own", true)]
    [InlineData("Team", true)]
    [InlineData("All", true)]
    public void Strict_enum_check_rejects_numeric_case_whitespace_and_unknown_values(string? value, bool expected) =>
        Assert.Equal(expected, DomainEnum.IsDefined<DataScope>(value));
}
