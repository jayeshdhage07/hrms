namespace Hrms.Application.Features.Payroll;

public sealed class PayrollIssue(string description) : Exception(description);
public sealed record Bracket(decimal Standard, decimal RebateLimit, decimal Rebate, bool Marginal, decimal[][] Bands);
public sealed record Rules(decimal WageFloor, decimal DeductionLimit, decimal Eps, decimal Edli, decimal Admin,
    decimal AdminMinimum, decimal DisabilityCeiling, decimal PtLimit, int[] LwfMonths, decimal Cess,
    decimal SavingsLimit, decimal SurchargeThreshold, int OldAgeBoundary, Bracket New, Bracket Old, int[] EsiPeriodStarts);
public sealed record Rate(int Id, string Code, DateOnly Starts, DateOnly? Ends = null, string? State = null,
    string? Gender = null, decimal LowerBound = 0, decimal? UpperBound = null, int? SpecialMonth = null,
    decimal? EmployeeAmount = null, decimal? EmployerAmount = null, decimal? EmployeePercent = null,
    decimal? EmployerPercent = null, decimal? WageCeiling = null);
public sealed record PayPart(int Id, string Code, string Kind, decimal Amount, int? BaseId = null,
    bool Prorate = true, bool Taxable = true, bool PtIncluded = true);
public sealed record Salary(int Id, DateOnly Starts, PayPart[] Parts, DateOnly? Ends = null, string PfMode = "Capped",
    bool Pension = true, decimal Vpf = 0, string EsiMode = "Assess", bool Disability = false,
    bool ExemptEmployee = false, bool ExemptEmployer = false, bool Lwf = true, bool PtExempt = false);
public sealed record Session(int Slots, decimal Units, bool IsPaid);
public sealed record WorkDay(DateOnly Date, string State, string Status, decimal LeaveDays, Session[] Leave);
public sealed record Declaration(int Id, string Status, string Regime, decimal Savings = 0, decimal OtherDeductions = 0,
    decimal Exemptions = 0, decimal PreviousIncome = 0, decimal PreviousTds = 0, decimal OtherIncome = 0,
    decimal Relief = 0, decimal AnnualPt = 0, decimal? FutureSalary = null);
public sealed record YearToDate(decimal Income, decimal Tax, decimal Pt);
public sealed record PayBank(string KeyVersion, byte[] AccountCiphertext);
public sealed record Identity(string KeyVersion, byte[]? PanCiphertext = null, byte[]? UanCiphertext = null, byte[]? EsiCiphertext = null);
public sealed record Correction(int SourceResultId, string Reference, decimal Amount, bool RecoveryApproved,
    DateOnly SourceMonth, Basis Original);
public sealed record CoveragePeriod(DateOnly Month);
public sealed record Person(int EmployeeId, string EmployeeCode, string Gender, DateOnly Joined,
    int Age, Salary[] Salaries, WorkDay[] Days, Declaration[] Declarations, YearToDate[] Prior, PayBank[] Banks,
    Identity[] Identities, Correction[] Adjustments, CoveragePeriod[] CoverageHistory, DateOnly? Exited = null,
    decimal? ConfirmedUnpaid = null, string? Resolution = null);
public sealed record PayInput(DateOnly Month, DateOnly PaymentDate, int TaxYear, int PeriodId, int PolicyId,
    bool IsVerified, Rules Policy, Rate[] Rates, Person[] People, decimal PriorBase = 0, decimal AdminPaid = 0,
    string? Employer = null);
public sealed record Masked(string Bank, string Pan, string? Uan, string? Esi, string? Tan);
public sealed record Segment(int RuleId, int Days, decimal Ceiling, decimal Base, decimal EmployeeRaw, decimal EmployerRaw);
public sealed record Basis(DateOnly Month, Rules Policy, Rate[] Rates, string Gender, decimal PriorPt, Salary Coverage,
    decimal Included, decimal Excluded, decimal PtSalary, decimal EntryWages, bool OnRegister, decimal PaidDays);
public sealed record Shares(decimal Pf, decimal Epf, decimal Eps, decimal Edli, decimal Esi, decimal EmployerEsi,
    decimal Pt, decimal Lwf, decimal EmployerLwf);
public sealed record Assessment(decimal Wages, decimal AddBack, decimal PfBase, decimal PensionBase, decimal EdliBase,
    decimal EsiBase, bool Covered, decimal PtSalary, int? PtRule, int? LwfRule, int EsiRule, Segment[] Segments,
    decimal EpsRaw, decimal EsiRaw, decimal EmployerEsiRaw, Shares Amounts);
public sealed record Posting(DateOnly SourceMonth, decimal PaidDays, string? Reference, Assessment Current,
    Assessment? Original, Shares Delta);
public sealed record PayLine(string Category, string Code, decimal Amount, DateOnly SourceMonth);
public sealed record Projection(Declaration Proof, YearToDate Prior, decimal Future, decimal AnnualSalary,
    decimal Standard, decimal PtDeduction, decimal Taxable, decimal SlabTax, decimal Rebate, decimal Cess,
    decimal AnnualTax, int Payments, decimal Tds);
public sealed record PayResult(int EmployeeId, string? Employer, Masked Identifiers, decimal Gross, decimal Net,
    decimal TaxablePay, decimal Tds, decimal Pt, decimal AdminBase, decimal Unpaid, Basis Basis,
    Projection Tax, Posting[] Postings, PayLine[] Lines, Correction[] Corrections);
public sealed record Batch(PayResult[] Results, decimal AdminCharge);
