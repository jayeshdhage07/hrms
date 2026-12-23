using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Organisation;
using Hrms.Domain;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using static Hrms.Domain.WorkforcePermissions;

namespace Hrms.Api.Controllers;

[ApiController]
public abstract class MasterController(MasterService service, CurrentUser current, Master kind) : ControllerBase
{
    [HttpGet, Authorize(Policy = OrgRead)]
    public Task<Page<MasterRow>> Search([FromQuery] Listing query, CancellationToken ct) =>
        service.List(current.Id, kind, query, ct);

    [HttpGet("{id:int:min(1)}"), Authorize(Policy = OrgRead)]
    public Task<MasterRow> Get(int id, CancellationToken ct) => service.Get(current.Id, kind, id, ct);

    [HttpPost, Authorize(Policy = OrgManage)]
    public async Task<IActionResult> Create(MasterEdit edit, CancellationToken ct)
    {
        var saved = await service.Save(current.Id, kind, null, edit, ct);
        return CreatedAtAction(nameof(Get), new { saved.Id }, saved);
    }

    [HttpPatch("{id:int:min(1)}"), Authorize(Policy = OrgManage)]
    public Task<Saved> Update(int id, MasterEdit edit, CancellationToken ct) =>
        service.Save(current.Id, kind, id, edit, ct);
}

[Route("api/v1/locations")]
public sealed class LocationsController(MasterService service, CurrentUser current)
    : MasterController(service, current, Master.Location);

[Route("api/v1/departments")]
public sealed class DepartmentsController(MasterService service, CurrentUser current)
    : MasterController(service, current, Master.Department);

[Route("api/v1/designations")]
public sealed class DesignationsController(MasterService service, CurrentUser current)
    : MasterController(service, current, Master.Designation);
