using FluentValidation;
using Hrms.Domain;

namespace Hrms.Application.Features.Payroll;

public sealed record ComponentRow(int Id, string Code, string Name, string Kind, bool Taxable, bool PtIncluded, bool Prorate);
public sealed record StructureRow(int Id, string Name, string Detail);
public sealed record SalaryRow(int Id, string EmployeeCode, string Name, DateTime EffectiveFrom, DateTime? EffectiveTo, string PfMode, bool Pension, decimal Vpf, string EsiMode, bool Lwf, bool PtExempt, byte[] RowVer);
public sealed record TaxRow(int Id, string EmployeeCode, int TaxYear, string Regime, decimal Savings, decimal OtherDeductions, decimal Exemptions, decimal PreviousIncome, decimal PreviousTds, decimal OtherIncome, decimal Relief, decimal AnnualPt, decimal? FutureSalary, string Status, string? ReviewNote, byte[] RowVer);
public sealed record RunRow(int Id, DateTime Month, DateTime PaymentDate, string State, int Revision, decimal? AdminCharge, byte[] RowVer, int Members, decimal? Net, bool IsMaker, bool IsPublished, int? ApprovedBy, DateTime? LockedAtUtc);
public sealed record MemberRow(int Id, string EmployeeCode, decimal? Unexplained, decimal? ConfirmedUnpaid, string? Resolution, decimal? Arrears, int? ResultId, decimal? Gross, decimal? Net, decimal? Tds, string? Result);
public sealed record PayslipRow(int Id, string EmployeeCode, DateTime Month, int Revision, decimal Net);
public sealed record OutputRow(int RunId, DateTime Month, DateTime PaymentDate, int Revision, decimal AdminCharge,
    int EmployeeId, string EmployeeCode, int ResultId, string Result, decimal Net, decimal Tds, string? Challan, DateTime? Deposited);
public sealed record ComponentEdit(string Code, string Name, string Kind, bool Taxable, bool PtIncluded, bool Prorate);
public sealed record Formula(int ComponentId, decimal Amount, int? BaseId = null);
public sealed record StructureEdit(string Name, Formula[] Lines);
public sealed record SalaryEdit(int EmployeeId, int StructureId, DateOnly EffectiveFrom, DateOnly? EffectiveTo,
    string PfMode, bool Pension, decimal Vpf, string EsiMode, bool Disability, bool ExemptEmployee,
    bool ExemptEmployer, bool Lwf, bool PtExempt);
public sealed record SalaryEnd(byte[] RowVer, DateOnly EffectiveTo);
public sealed record TaxEdit(int TaxYear, string Regime, decimal Savings = 0, decimal OtherDeductions = 0,
    decimal Exemptions = 0, decimal PreviousIncome = 0, decimal PreviousTds = 0, decimal OtherIncome = 0,
    decimal Relief = 0, decimal AnnualPt = 0, decimal? FutureSalary = null);
public sealed record TaxReview(byte[] RowVer, bool Accept, string Note);
public sealed record DraftEdit(DateOnly Month, DateOnly PaymentDate, int[] Employees);
public sealed record PayAdjustmentEdit(byte[] RowVer, int EmployeeId, decimal? ConfirmedUnpaid = null,
    string? Resolution = null, int? SourceResultId = null, decimal? Amount = null, string? Reference = null,
    bool RecoveryApproved = false);
public sealed record Transition(byte[] RowVer, string? Reason = null);
public sealed record DepositEdit(string Challan, DateOnly Deposited, decimal Amount);

public interface IPayrollStore
{
    Task<Page<ComponentRow>> ComponentPage(int actor, PageOptions page, CancellationToken ct);
    Task<Page<StructureRow>> StructurePage(int actor, PageOptions page, CancellationToken ct);
    Task<Page<SalaryRow>> SalaryPage(int actor, PageOptions page, CancellationToken ct);
    Task<Page<TaxRow>> TaxPage(int actor, PageOptions page, CancellationToken ct);
    Task<Page<RunRow>> RunPage(int actor, PageOptions page, CancellationToken ct);
    Task<Page<MemberRow>> MemberPage(int actor, int id, PageOptions page, CancellationToken ct);
    Task<Page<PayslipRow>> PayslipPage(int actor, PageOptions page, CancellationToken ct);
    Task<Saved> Component(int actor, ComponentEdit edit, CancellationToken ct);
    Task<Saved> Structure(int actor, StructureEdit edit, CancellationToken ct);
    Task<Saved> Salary(int actor, SalaryEdit edit, CancellationToken ct);
    Task Close(int actor, int id, SalaryEnd edit, CancellationToken ct);
    Task<Saved> Declare(int actor, TaxEdit edit, CancellationToken ct);
    Task<Saved> SubmitFor(int actor, int id, TaxEdit edit, CancellationToken ct);
    Task Review(int actor, int id, TaxReview edit, CancellationToken ct);
    Task<Saved> Draft(int actor, DraftEdit edit, CancellationToken ct);
    Task<Saved> Adjust(int actor, int id, PayAdjustmentEdit edit, CancellationToken ct);
    Task Deposit(int actor, int id, DepositEdit edit, CancellationToken ct);
    Task<Saved> Approve(int actor, int id, Transition edit, bool allowProvisional, CancellationToken ct);
    Task<Saved> Withdraw(int actor, int id, Transition edit, CancellationToken ct);
    Task<Saved> Lock(int actor, int id, Transition edit, bool allowProvisional, CancellationToken ct);
    Task<Saved> Publish(int actor, int id, Transition edit, bool allowProvisional, CancellationToken ct);
    Task<Saved> Calculate(int actor, int id, byte[] version, Func<PayInput,Task<Batch>> compute, CancellationToken ct);
    Task<OutputRow[]> Output(int actor, int id, string kind, CancellationToken ct);
}

public sealed class ComponentValidator : AbstractValidator<ComponentEdit>
{
    public ComponentValidator()
    {
        RuleFor(x=>x.Code).NotEmpty().Matches(@"^[A-Za-z][A-Za-z0-9_-]{0,19}$")
            .Must(x => x?.ToUpperInvariant() is not ("PF" or "ESI" or "PT" or "LWF" or "TDS" or "VPF" or "ARREARS"));
        RuleFor(x=>x.Name).NotEmpty().MaximumLength(100);
        RuleFor(x=>x.Kind).Must(DomainEnum.IsDefined<SalaryComponentKind>);
        RuleFor(x=>x).Must(x=>x.Kind!=nameof(SalaryComponentKind.Deduction) || !x.Taxable && !x.PtIncluded);
    }
}

public static class PayrollValidation
{
    private static bool Amount(decimal n) => n is >=0 and <1000000000000 && decimal.Round(n,2)==n;
    private static bool Reference(string? value, int length) => value is { Length: > 0 } && value.Length<=length &&
        char.IsAsciiLetterOrDigit(value[0]) && value.All(c=>char.IsAsciiLetterOrDigit(c) || c is '-' or '_' or '/');
    private static bool Note(string? value) => value?.Length<=300 && !string.IsNullOrWhiteSpace(value);
    public static void Check(object edit)
    {
        if (edit is ComponentEdit c) { new ComponentValidator().Check(c); return; }
        if (edit is StructureEdit s)
        {
            if (!Note(s.Name) || s.Name.Length>100 || s.Lines is not { Length: >0 and <=100 } ||
                s.Lines.Any(l=>l is null || l.ComponentId<=0 || !Amount(l.Amount) || l.Amount<=0)) throw new RequestFailure(400);
            PayrollMath.Resolve(s.Lines.Select(l=>new PayPart(l.ComponentId,"","",l.Amount,l.BaseId)).ToArray());
            return;
        }
        bool ok = edit switch
        {
            SalaryEdit x => x.EmployeeId>0 && x.StructureId>0 && x.EffectiveFrom!=default && !(x.EffectiveTo<x.EffectiveFrom)
                && Amount(x.Vpf) && DomainEnum.IsDefined<PfMode>(x.PfMode) && (x.PfMode!=nameof(PfMode.Excluded) || !x.Pension && x.Vpf==0)
                && DomainEnum.IsDefined<EsiMode>(x.EsiMode),
            SalaryEnd x => x.RowVer is {Length:8} && x.EffectiveTo!=default,
            TaxEdit x => x.TaxYear is >=1900 and <=9998 && DomainEnum.IsDefined<TaxRegime>(x.Regime) &&
                new[] {x.Savings,x.OtherDeductions,x.Exemptions,x.PreviousIncome,x.PreviousTds,x.OtherIncome,x.Relief,x.AnnualPt,x.FutureSalary??0}.All(Amount)
                && (x.Regime==nameof(TaxRegime.Old) || x.Savings+x.OtherDeductions+x.Exemptions+x.AnnualPt==0),
            TaxReview x => x.RowVer is {Length:8} && Note(x.Note),
            DraftEdit x => x.Month.Day==1 && x.PaymentDate.Year==x.Month.Year && x.PaymentDate.Month==x.Month.Month &&
                x.Employees is {Length:>0} && x.Employees.All(i=>i>0) && x.Employees.Distinct().Count()==x.Employees.Length,
            PayAdjustmentEdit x => x.RowVer is {Length:8} && x.EmployeeId>0 && (x.SourceResultId is >0
                ? x.Amount is >0 && Amount(x.Amount.Value) && Reference(x.Reference,50) && x.ConfirmedUnpaid==null
                : x.SourceResultId==null && x.ConfirmedUnpaid is >=0 and <=31 && x.ConfirmedUnpaid%.5m==0 && Note(x.Resolution)),
            Transition x => x.RowVer is {Length:8} && (x.Reason is null || DomainEnum.IsDefined<WithdrawalReason>(x.Reason)),
            DepositEdit x => x.Deposited!=default && Reference(x.Challan,40) && x.Amount>0 && Amount(x.Amount),
            _ => false
        };
        if (!ok) throw new RequestFailure(400);
    }
}
