using FluentValidation;

namespace Hrms.Application.Features.Exits;

public sealed record SeparationRow(int Id, int EmployeeId, string EmployeeCode, DateTime RequestDate, DateTime? Proposed, DateTime? LastDay, int? NoticeDays, DateTime? NoticeEnd, string Stage, int Pending, int? SettlementId, string? SettlementStage, bool IsSelf, byte[] RowVer);
public sealed record ChecklistRow(int Id, string Name, int AssignedUserId, bool AssignedToMe, DateTime? CompletedAtUtc, string? Remarks);
public sealed record OwnerRow(int Id, string Name);
public sealed record ExitPolicyRow(int Id, string EmploymentType, DateTime EffectiveFrom, int NoticeDays, string? EarnedLeave, decimal? Divisor);
public sealed record ChecklistOwner(string Name,int AssignedUserId);
public sealed record Resignation(DateOnly Proposed, DateOnly? RequestDate=null);
public sealed record ExitDecision(byte[] RowVer, DateOnly? LastDay=null, string? Note=null, decimal Recovery=0,
    ChecklistOwner[]? Owners=null, string? Name=null, int? AssignedUserId=null);
public sealed record ExitPolicyEdit(string EmploymentType,DateOnly EffectiveFrom,int NoticeDays,int EarnedLeaveId,decimal Divisor);

public sealed class ExitValidator : AbstractValidator<ExitDecision>
{
    public ExitValidator()
    {
        RuleFor(x=>x.RowVer).NotNull().Must(v=>v is {Length:8});
        RuleFor(x=>x.Note).MaximumLength(300);
        RuleFor(x=>x.Recovery).GreaterThanOrEqualTo(0).PrecisionScale(18,2,true);
        RuleFor(x=>x.Name).MaximumLength(150);
        RuleFor(x=>x.Owners).Must(x=>x is null || x.Length<=100 && x.All(o=>o!=null && !string.IsNullOrWhiteSpace(o.Name)
            && o.Name.Length<=150 && o.AssignedUserId>0));
    }
}

public interface IExits
{
    Task<Page<SeparationRow>> Separation(int actor, int? id, PageOptions page, CancellationToken ct);
    Task<Page<ChecklistRow>> Checklist(int actor, int? id, PageOptions page, CancellationToken ct);
    Task<Page<OwnerRow>> Owner(int actor, int? id, PageOptions page, CancellationToken ct);
    Task<Page<ExitPolicyRow>> ExitPolicy(int actor, PageOptions page, CancellationToken ct);
    Task<Saved> Policy(int actor,ExitPolicyEdit edit,CancellationToken ct);
    Task<Saved> Submit(int actor,int? employeeId,Resignation edit,CancellationToken ct);
    Task<Saved> DecideExit(int actor,int id,string action,int? itemId,ExitDecision edit,CancellationToken ct);
    Task Expire(CancellationToken ct);
}
