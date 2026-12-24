using System.ComponentModel.DataAnnotations;
using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Domain;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Hrms.Api.Controllers;

public sealed class PageQuery
{
    [Range(1, int.MaxValue)] public int PageNumber { get; init; } = 1;
    [Range(1, 100)] public int PageSize { get; init; } = 20;
    public Paging ToPaging() => new(PageNumber, PageSize);
}

[RecentAuthentication]
[ApiController, Route("api/v1/users"), Authorize(Policy = Permissions.Users)]
public sealed class UsersController(IAccess access, CurrentUser current, AccountValidator validator,
    IPasswords passwords, IPasswordScreen screen) : ControllerBase
{
    [HttpGet]
    public Task<Page<Account>> List([FromQuery] PageQuery query, CancellationToken ct) =>
        access.Users(current.Id, query.ToPaging(), null, ct);

    [HttpGet("{id:int:min(1)}")]
    public async Task<Account> Get(int id, CancellationToken ct) =>
        (await access.Users(current.Id, new Paging(), id, ct)).Items.SingleOrDefault() ?? throw new RequestFailure(404);

    [HttpPost]
    public async Task<IActionResult> Create(NewAccount request, CancellationToken ct)
    {
        if (!validator.Validate(request).IsValid) throw new RequestFailure(400);
        screen.Check(request.Password);
        var id = await access.Create(current.Id, request, passwords.Hash(request.Password), ct);
        return CreatedAtAction(nameof(Get), new { id }, new { id });
    }

    [HttpPatch("{id:int:min(1)}")]
    public async Task<IActionResult> Update(int id, AccountEdit request, CancellationToken ct)
    {
        if (request.RowVer is not { Length: 8 } || request.EmployeeId <= 0) throw new RequestFailure(400);
        await access.Update(current.Id, id, request, ct);
        return NoContent();
    }

    [HttpPost("{id:int:min(1)}/revoke-sessions")]
    public async Task<IActionResult> Revoke(int id, CancellationToken ct)
    {
        await access.RevokeSessions(current.Id, id, ct);
        return NoContent();
    }
}

[RecentAuthentication]
[ApiController, Route("api/v1/roles"), Authorize(Policy = Permissions.Roles)]
public sealed class RolesController(IAccess access, CurrentUser current, GrantValidator validator) : ControllerBase
{
    [HttpGet]
    public Task<Page<Role>> List([FromQuery] PageQuery query, CancellationToken ct) =>
        access.Roles(current.Id, query.ToPaging(), null, ct);

    [HttpGet("{id:int:min(1)}")]
    public async Task<Role> Get(int id, CancellationToken ct) =>
        (await access.Roles(current.Id, new Paging(), id, ct)).Items.SingleOrDefault() ?? throw new RequestFailure(404);

    [HttpGet("/api/v1/permissions")]
    public Task<Page<Permission>> PermissionsList([FromQuery] PageQuery query, CancellationToken ct) =>
        access.Permissions(current.Id, query.ToPaging(), ct);

    [HttpPost]
    public async Task<IActionResult> Create(NewRole request, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(request.Name) || request.Name.Length > 50) throw new RequestFailure(400);
        var id = await access.CreateRole(current.Id, request.Name.Trim(), ct);
        return CreatedAtAction(nameof(Get), new { id }, new { id });
    }

    [HttpPut("{id:int:min(1)}/permissions")]
    public async Task<IActionResult> SetPermissions(int id, PermissionAssignment request, CancellationToken ct)
    {
        if (!validator.Validate(request).IsValid) throw new RequestFailure(400);
        await access.SetPermissions(current.Id, id, request, ct);
        return NoContent();
    }

    [HttpPut("/api/v1/users/{id:int:min(1)}/roles")]
    public async Task<IActionResult> SetRoles(int id, RoleAssignment request, CancellationToken ct)
    {
        if (request.RowVer is not { Length: 8 } || request.RoleIds is not { Length: <= 1000 } ||
            request.RoleIds.Any(x => x <= 0)) throw new RequestFailure(400);
        await access.SetRoles(current.Id, id, request, ct);
        return NoContent();
    }
}
