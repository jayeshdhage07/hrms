using Hrms.Api.Security;
using Hrms.Application;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Hrms.Api.Controllers;

[ApiController, Authorize, Route("api/v1/privacy")]
public sealed class PrivacyController(IPrivacy store, CurrentUser user, IConfiguration config, TimeProvider clock) : ControllerBase
{
    private string Version => config["Privacy:Version"] ?? "Draft";
    private string? Purpose => config["Privacy:OptionalPurpose"];
    private int? ResponseDays => config.GetValue<int?>("Privacy:ResponseDays") is int days and >= 1 and <= 90 ? days : null;

    [AllowAnonymous, HttpGet("notice")]
    public object Notice() => new { Version, Contact = config["Privacy:Contact"], ResponseDays,
        Text = config["Privacy:Notice"], OptionalPurpose = Purpose };

    [HttpGet("requests")]
    public Task<Page<PrivacyCase>> Own([FromQuery] Paging page, CancellationToken ct) => List(false, page, ct);

    [HttpGet("queue"), Authorize(Policy = "Privacy.Manage")]
    public Task<Page<PrivacyCase>> Queue([FromQuery] Paging page, CancellationToken ct) => List(true, page, ct);

    private Task<Page<PrivacyCase>> List(bool queue, Paging page, CancellationToken ct)
    {
        if (page.PageNumber < 1 || page.PageSize is < 1 or > 100) throw new RequestFailure(400);
        return store.Cases(user.Id, queue, page, ct);
    }

    [HttpPost("requests")]
    public Task<int> RequestCase(PrivacyRequest request, CancellationToken ct)
    {
        if (request.Kind is not ("Access" or "Erasure" or "Correction" or "Grievance" or "Nomination"
            or "Notice" or "Consent" or "Withdrawal")) throw new RequestFailure(400);
        if (request.Kind is "Consent" or "Notice" && (request.NoticeVersion != Version || Version == "Draft" || string.IsNullOrWhiteSpace(config["Privacy:Notice"])
            || string.IsNullOrWhiteSpace(config["Privacy:Contact"]) ||
            (request.Kind == "Consent" && string.IsNullOrWhiteSpace(Purpose)))) throw new RequestFailure(409);
        DateOnly? due = ResponseDays is int days && request.Kind is not ("Consent" or "Notice") ? Today.AddDays(days) : null;
        return Open(request.Kind, request.Kind is "Consent" or "Withdrawal" ? Purpose : null, due, ct);
    }

    private DateOnly Today => DateOnly.FromDateTime(clock.GetUtcNow().UtcDateTime.AddMinutes(330));

    [HttpPost("queue"), Authorize(Policy = "Privacy.Manage"), RecentAuthentication]
    public Task<int> Register(PrivacyRequest request, CancellationToken ct)
    {
        if (request.Kind == "Incident") return Open(request.Kind, null, Today, ct);
        if (request.Kind != "Retention" || request.ReviewDate is null || request.RecordGroup is not
            ("Workforce" or "Documents" or "Payroll" or "Attendance" or "Security" or "Privacy")) throw new RequestFailure(400);
        return Open(request.Kind, request.RecordGroup, request.ReviewDate, ct);
    }

    private Task<int> Open(string kind, string? purpose, DateOnly? due, CancellationToken ct)
    {
        if (Version.Length is 0 or > 80 || purpose?.Length > 250) throw new RequestFailure(503);
        return store.OpenCase(user.Id, kind, Version, purpose, due, ct);
    }

    [HttpPost("queue/{id:int:min(1)}"), Authorize(Policy = "Privacy.Manage"), RecentAuthentication]
    public Task Decide(int id, PrivacyDecision decision, CancellationToken ct)
    {
        if (decision.RowVer is not { Length: 8 } || decision.Stage is not ("Review" or "Hold" or "Completed" or "Declined"))
            throw new RequestFailure(400);
        return store.DecideCase(user.Id, id, decision, ct);
    }
}
