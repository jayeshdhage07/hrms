using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Bank;
using Hrms.Application.Features.Statutory;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using static Hrms.Domain.WorkforcePermissions;

namespace Hrms.Api.Controllers;

[RecentAuthentication]
[ApiController, Route("api/v1/employees/{id:int:min(1)}")]
public sealed class ProtectedDetailsController(StatutoryService statutory, BankService bank, CurrentUser current) : ControllerBase
{
    private static DateOnly BusinessDate(DateOnly? asOf) => asOf ??
        DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeBySystemTimeZoneId(DateTime.UtcNow, "India Standard Time"));

    [HttpGet("identity"), Authorize(Policy = IdentityRead)]
    public Task<Identity> IdentityDetails(int id, CancellationToken ct) => statutory.GetIdentity(current.Id, id, ct);

    [HttpPut("identity"), Authorize(Policy = IdentityManage)]
    public Task<Saved> UpdateIdentity(int id, IdentityEdit data, CancellationToken ct) =>
        statutory.UpdateIdentity(current.Id, id, data, ct);

    [HttpGet("statutory"), Authorize(Policy = IdentityRead)]
    public Task<StatutoryView> Statutory(int id, [FromQuery] DateOnly? asOf, CancellationToken ct) =>
        statutory.Get(current.Id, id, BusinessDate(asOf), ct);

    [HttpPut("statutory"), Authorize(Policy = IdentityManage)]
    public Task<Saved> SaveStatutory(int id, StatutoryEdit data, CancellationToken ct) =>
        statutory.Save(current.Id, id, data, ct);

    [HttpGet("bank"), Authorize(Policy = IdentityRead)]
    public Task<BankView> Bank(int id, [FromQuery] DateOnly? asOf, CancellationToken ct) =>
        bank.Get(current.Id, id, BusinessDate(asOf), ct);

    [HttpPut("bank"), Authorize(Policy = IdentityManage)]
    public Task<Saved> SaveBank(int id, BankEdit data, CancellationToken ct) => bank.Save(current.Id, id, data, ct);
}
