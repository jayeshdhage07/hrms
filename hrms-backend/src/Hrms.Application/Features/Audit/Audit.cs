namespace Hrms.Application.Features.Audit;

public sealed record AuditEvent(long Id,DateTime OccurredAtUtc,int? UserId,string Action,string EntityName,long? EntityId);
public sealed class AuditQuery
{
    public int PageNumber {get;init;}=1;
    public int PageSize {get;init;}=20;
    public int? UserId {get;init;}
    public DateOnly? FromDate {get;init;}
    public DateOnly? ToDate {get;init;}
    public string? Search {get;init;}
    public void Check()
    {
        if (Search?.Length>100 || PageNumber<1 || PageSize is <1 or >100 || UserId<0 || FromDate>ToDate ||
            FromDate?.Year<1900 || ToDate?.Year<1900) throw new RequestFailure(400);
    }
}
public interface IAudit
{
    Task<Page<AuditEvent>> Events(int actor,AuditQuery query,long? id,CancellationToken ct);
}
