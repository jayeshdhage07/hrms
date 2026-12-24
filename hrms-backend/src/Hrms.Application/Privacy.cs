namespace Hrms.Application;

public sealed record PrivacyCase(int CaseId, int UserId, string Kind, string PolicyVersion, string? Purpose,
    string Stage, DateTime? DueDate, DateTime CreatedAtUtc, byte[] RowVer);
public sealed record PrivacyRequest(string Kind, string? RecordGroup = null, DateOnly? ReviewDate = null, string? NoticeVersion = null);
public sealed record PrivacyDecision(string Stage, byte[] RowVer);

public interface IPrivacy
{
    Task<Page<PrivacyCase>> Cases(int actor, bool queue, Paging page, CancellationToken ct);
    Task<int> OpenCase(int actor, string kind, string version, string? purpose, DateOnly? due, CancellationToken ct);
    Task DecideCase(int actor, int id, PrivacyDecision decision, CancellationToken ct);
}
