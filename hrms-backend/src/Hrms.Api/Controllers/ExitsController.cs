using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Application.Features;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Hrms.Application.Features.Exits;

namespace Hrms.Api.Controllers;

[ApiController,Route("api/v1")]
public sealed class ExitsController(IExits store,CurrentUser user) : ControllerBase
{
    [HttpGet("exits"),Authorize(Policy="Exit.Read")]
    public Task<Page<SeparationRow>> Separation([FromQuery] Listing q,CancellationToken ct) =>
        store.Separation(user.Id,null,q.Validate("Id"),ct);

    [HttpGet("exits/{id:int:min(1)}/clearances"),Authorize(Policy="Exit.Read")]
    public Task<Page<ChecklistRow>> Checklist(int id,[FromQuery] Listing q,CancellationToken ct) =>
        store.Checklist(user.Id,id,q.Validate("Id"),ct);

    [HttpGet("exits/{id:int:min(1)}/owners"),Authorize(Policy="Exit.Manage")]
    public Task<Page<OwnerRow>> Owner(int id,[FromQuery] Listing q,CancellationToken ct) =>
        store.Owner(user.Id,id,q.Validate("Id"),ct);

    [HttpGet("exits/policies"),Authorize(Policy="Exit.Manage")]
    public Task<Page<ExitPolicyRow>> ExitPolicy([FromQuery] Listing q,CancellationToken ct) =>
        store.ExitPolicy(user.Id,q.Validate("Id"),ct);

    [HttpGet("exits/{id:int:min(1)}"),Authorize(Policy="Exit.Read")]
    public async Task<SeparationRow> Get(int id,CancellationToken ct) =>
        (await store.Separation(user.Id,id,new Listing().Validate("Id"),ct)).Items.SingleOrDefault() ?? throw new RequestFailure(404);

    [HttpPost("exits/policies"),Authorize(Policy="Exit.Manage")]
    public async Task<IActionResult> Policy(ExitPolicyEdit edit,CancellationToken ct)
    {
        if (!Validation.EmploymentType(edit.EmploymentType) || edit.EffectiveFrom.Year<1900 ||
            edit.NoticeDays is <0 or >3650 || edit.EarnedLeaveId<=0 || edit.Divisor is <=0 or >9999 ||
            decimal.Round(edit.Divisor,2)!=edit.Divisor) throw new RequestFailure(400);
        return StatusCode(201,await store.Policy(user.Id,edit,ct));
    }

    [HttpPost("exits"),Authorize(Policy="Exit.Request")]
    public async Task<IActionResult> Own(Resignation edit,CancellationToken ct) =>
        StatusCode(201,await store.Submit(user.Id,null,edit,ct));

    [HttpPost("employees/{employeeId:int:min(1)}/exits"),Authorize(Policy="Exit.Manage")]
    public async Task<IActionResult> Submit(int employeeId,Resignation edit,CancellationToken ct) =>
        StatusCode(201,await store.Submit(user.Id,employeeId,edit,ct));

    [HttpPost("exits/{id:int:min(1)}/accept"),Authorize(Policy="Exit.Manage")]
    public Task<Saved> Accept(int id,ExitDecision edit,CancellationToken ct) =>
        Apply(id,"Accept",null,edit,ct);

    [HttpPost("exits/{id:int:min(1)}/reject"),Authorize(Policy="Exit.Manage")]
    public Task<Saved> Reject(int id,ExitDecision edit,CancellationToken ct) =>
        Apply(id,"Reject",null,edit,ct);

    [HttpPost("exits/{id:int:min(1)}/close"),Authorize(Policy="Exit.Manage")]
    public Task<Saved> Close(int id,ExitDecision edit,CancellationToken ct) =>
        Apply(id,"Close",null,edit,ct);

    [HttpPost("exits/{id:int:min(1)}/withdraw"),Authorize(Policy="Exit.Request")]
    public Task<Saved> Withdraw(int id,ExitDecision edit,CancellationToken ct) =>
        Apply(id,"Withdraw",null,edit,ct);

    [HttpPost("exits/{id:int:min(1)}/clearances"),Authorize(Policy="Exit.Manage")]
    public Task<Saved> Add(int id,ExitDecision edit,CancellationToken ct) =>
        Apply(id,"Add",null,edit,ct);

    [HttpPost("exits/{id:int:min(1)}/clearances/{itemId:int:min(1)}/assign"),Authorize(Policy="Exit.Manage")]
    public Task<Saved> Assign(int id,int itemId,ExitDecision edit,CancellationToken ct) =>
        Apply(id,"Assign",itemId,edit,ct);

    [HttpPost("exits/{id:int:min(1)}/clearances/{itemId:int:min(1)}/complete"),Authorize(Policy="Exit.Clear")]
    public Task<Saved> Complete(int id,int itemId,ExitDecision edit,CancellationToken ct) =>
        Apply(id,"Complete",itemId,edit,ct);

    private Task<Saved> Apply(int id,string action,int? item,ExitDecision edit,CancellationToken ct)
    {
        new ExitValidator().Check(edit);
        if (action=="Accept" && (edit.LastDay is null || edit.Owners is not {Length:>0}) ||
            action is "Close" or "Reject" && string.IsNullOrWhiteSpace(edit.Note) ||
            action=="Add" && string.IsNullOrWhiteSpace(edit.Name)) throw new RequestFailure(400);
        return store.DecideExit(user.Id,id,action,item,edit,ct);
    }
}
