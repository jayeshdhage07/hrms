using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Application.Features;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Hrms.Application.Features.Reports;
using Hrms.Application.Features.Audit;

namespace Hrms.Api.Controllers;

[ApiController, Route("api/v1")]
public sealed class ReportsController(IReports reports, IAudit audit, CurrentUser user) : ControllerBase
{
    [HttpGet("dashboard"),Authorize]
    public Task<Card[]> Dashboard(CancellationToken ct) => reports.Dashboard(user.Id,ct);

    [HttpGet("reports/headcount"),Authorize(Policy="Report.Workforce")]
    public Task<Page<ReportRow>> Headcount([FromQuery] ReportQuery q,CancellationToken ct) => Query("headcount",q,false,ct);

    [HttpGet("reports/headcount/csv"),Authorize(Policy="Report.Workforce"),Authorize(Policy="Report.Export"),EnableRateLimiting("export")]
    public Task<IActionResult> HeadcountCsv([FromQuery] ReportQuery q,CancellationToken ct) => Export("headcount",q,ct);

    [HttpGet("reports/attrition"),Authorize(Policy="Report.Workforce")]
    public Task<Page<ReportRow>> Attrition([FromQuery] ReportQuery q,CancellationToken ct) => Query("attrition",q,false,ct);

    [HttpGet("reports/attrition/csv"),Authorize(Policy="Report.Workforce"),Authorize(Policy="Report.Export"),EnableRateLimiting("export")]
    public Task<IActionResult> AttritionCsv([FromQuery] ReportQuery q,CancellationToken ct) => Export("attrition",q,ct);

    [HttpGet("reports/attendance"),Authorize(Policy="Report.Time")]
    public Task<Page<ReportRow>> Attendance([FromQuery] ReportQuery q,CancellationToken ct) => Query("attendance",q,false,ct);

    [HttpGet("reports/attendance/csv"),Authorize(Policy="Report.Time"),Authorize(Policy="Report.Export"),EnableRateLimiting("export")]
    public Task<IActionResult> AttendanceCsv([FromQuery] ReportQuery q,CancellationToken ct) => Export("attendance",q,ct);

    [HttpGet("reports/payroll"),Authorize(Policy="Report.Payroll")]
    public Task<Page<ReportRow>> Payroll([FromQuery] ReportQuery q,CancellationToken ct) => Query("payroll",q,false,ct);

    [HttpGet("reports/payroll/csv"),Authorize(Policy="Report.Payroll"),Authorize(Policy="Report.Export"),EnableRateLimiting("export")]
    public Task<IActionResult> PayrollCsv([FromQuery] ReportQuery q,CancellationToken ct) => Export("payroll",q,ct);

    private Task<Page<ReportRow>> Query(string kind,ReportQuery q,bool export,CancellationToken ct)
    {
        q.Check();
        return reports.Report(user.Id,kind,q,export,ct);
    }

    private async Task<IActionResult> Export(string kind,ReportQuery q,CancellationToken ct)
    {
        q.Check();
        await using var rows = reports.Export(user.Id,kind,q,ct).GetAsyncEnumerator(ct);
        // Resolve permission, scope and size errors before committing any response bytes.
        var more = await rows.MoveNextAsync();
        Response.ContentType = "text/csv; charset=utf-8";
        Response.Headers.ContentDisposition = $"attachment; filename={kind}.csv";
        await using var writer = new StreamWriter(Response.Body, System.Text.Encoding.UTF8, 16384, leaveOpen:true);
        await writer.WriteLineAsync(ReportCsv.Line(kind).AsMemory(),ct);
        while (more)
        {
            await writer.WriteLineAsync(ReportCsv.Line(kind,rows.Current).AsMemory(),ct);
            more = await rows.MoveNextAsync();
        }
        await writer.FlushAsync(ct);
        return new EmptyResult();
    }

    [HttpGet("audit/events"),Authorize(Policy="Audit.Read")]
    public Task<Page<AuditEvent>> Events([FromQuery] AuditQuery q,CancellationToken ct)
    {
        q.Check();
        return audit.Events(user.Id,q,null,ct);
    }

    [HttpGet("audit/events/{id:long:min(1)}"),Authorize(Policy="Audit.Read")]
    public async Task<AuditEvent> Event(long id,CancellationToken ct) =>
        (await audit.Events(user.Id,new AuditQuery(),id,ct)).Items.SingleOrDefault() ?? throw new RequestFailure(404);
}
