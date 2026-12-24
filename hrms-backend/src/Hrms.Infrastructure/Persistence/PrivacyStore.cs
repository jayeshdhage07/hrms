using Dapper;
using Hrms.Application;

namespace Hrms.Infrastructure.Persistence;

public sealed partial class SqlStore : IPrivacy
{
    public Task<Page<PrivacyCase>> Cases(int actor, bool queue, Paging page, CancellationToken ct) =>
        QueryRows<PrivacyCase>("hr.usp_Privacy_Page", new { ActorUserId = actor, queue, page.PageNumber, page.PageSize }, ct);

    public Task<int> OpenCase(int actor, string kind, string version, string? purpose, DateOnly? due, CancellationToken ct) =>
        db.QuerySingleAsync<int>(Command("hr.usp_Privacy_Open", new { ActorUserId = actor, kind,
            PolicyVersion = version, purpose, DueDate = due?.ToDateTime(TimeOnly.MinValue) }, ct));

    public Task DecideCase(int actor, int id, PrivacyDecision decision, CancellationToken ct) =>
        db.ExecuteAsync(Command("hr.usp_Privacy_Decide", new { ActorUserId = actor, id, decision.Stage, decision.RowVer }, ct));
}
