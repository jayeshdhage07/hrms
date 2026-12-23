using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Employees;
using Hrms.Application.Features.EmploymentHistory;
using Hrms.Domain;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using static Hrms.Domain.WorkforcePermissions;

namespace Hrms.Api.Controllers;

[ApiController, Route("api/v1/employees")]
public sealed class EmployeesController(EmployeeService service, CurrentUser current) : ControllerBase
{
    [HttpGet, Authorize(Policy = WorkforcePermissions.Directory)]
    public Task<Page<Employee>> Search([FromQuery] Listing query, CancellationToken ct) =>
        service.List(current.Id, query, ct);

    [HttpGet("{id:int:min(1)}"), Authorize(Policy = WorkforcePermissions.Directory)]
    public Task<Employee> Get(int id, CancellationToken ct) => service.Get(current.Id, id, ct);

    [HttpGet("me"), Authorize(Policy = WorkforcePermissions.Directory)]
    public Task<Employee> Self(CancellationToken ct) =>
        service.Get(current.Id, current.Profile?.EmployeeId ?? throw new RequestFailure(403), ct);

    [HttpPost, Authorize(Policy = "Employee.Create")]
    public async Task<IActionResult> Create(EmployeeEdit edit, CancellationToken ct)
    {
        var saved = await service.Save(current.Id, null, edit, ct);
        return CreatedAtAction(nameof(Get), new { saved.Id }, saved);
    }

    [HttpPatch("{id:int:min(1)}"), Authorize(Policy = EmployeeWrite)]
    public Task<Saved> Edit(int id, EmployeeEdit edit, CancellationToken ct) => service.Save(current.Id, id, edit, ct);

    [HttpDelete("{id:int:min(1)}"), Authorize(Policy = EmployeeWrite)]
    public async Task<IActionResult> Delete(int id, [FromBody] RecordVersion data, CancellationToken ct)
    {
        await service.Delete(current.Id, id, data.RowVer, ct);
        return NoContent();
    }
}

public sealed record RecordVersion(byte[] RowVer);

[ApiController, Route("api/v1/employees/{id:int:min(1)}/history")]
public sealed class HistoryController(HistoryService service, CurrentUser current) : ControllerBase
{
    [HttpGet, Authorize(Policy = HistoryRead)]
    public Task<Page<Assignment>> Search(int id, [FromQuery] Listing query, CancellationToken ct) =>
        service.List(current.Id, id, query, ct);

    [HttpPost, Authorize(Policy = EmployeeWrite)]
    public Task<Saved> Add(int id, PriorAssignment entry, CancellationToken ct) => service.Add(current.Id, id, entry, ct);
}
