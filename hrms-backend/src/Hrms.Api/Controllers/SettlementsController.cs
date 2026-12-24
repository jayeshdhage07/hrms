using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Application.Features;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Hrms.Application.Features.Settlements;

namespace Hrms.Api.Controllers;

[RecentAuthentication]
[ApiController, Route("api/v1")]
public sealed class SettlementsController(ISettlements store, CurrentUser user,IHostEnvironment env) : ControllerBase
{
    [HttpPost("exits/{id:int:min(1)}/settlements"),Authorize(Policy="Payroll.Prepare")]
    public async Task<IActionResult> Calculate(int id,SettlementEdit edit,CancellationToken ct)
    {
        Validation.Version(edit.RowVer);
        return StatusCode(201,await store.Calculate(user.Id,id,edit,env.IsDevelopment(),ct));
    }

    [HttpGet("settlements/{id:int:min(1)}"),Authorize(Policy="Settlement.Read")]
    public Task<SettlementView> Read(int id,CancellationToken ct) => store.Read(user.Id,id,false,ct);

    [HttpGet("settlements/{id:int:min(1)}/statement"),Authorize(Policy="Settlement.Read")]
    public async Task<IActionResult> Statement(int id,CancellationToken ct) =>
        File(Settlement.Statement(await store.Read(user.Id,id,true,ct)),"application/pdf",$"settlement-{id}.pdf");

    [HttpPost("settlements/{id:int:min(1)}/approve"),Authorize(Policy="Payroll.Approve")]
    public Task<Saved> Approve(int id,SettlementVersion edit,CancellationToken ct)
    {
        Validation.Version(edit.RowVer);
        return store.Decide(user.Id,id,edit.RowVer,"Approve",env.IsDevelopment(),ct);
    }

    [HttpPost("settlements/{id:int:min(1)}/withdraw"),Authorize(Policy="Payroll.Approve")]
    public Task<Saved> Withdraw(int id,SettlementVersion edit,CancellationToken ct)
    {
        Validation.Version(edit.RowVer);
        return store.Decide(user.Id,id,edit.RowVer,"Withdraw",env.IsDevelopment(),ct);
    }

    [HttpPost("settlements/{id:int:min(1)}/publish"),Authorize(Policy="Settlement.Publish")]
    public Task<Saved> Publish(int id,SettlementVersion edit,CancellationToken ct)
    {
        Validation.Version(edit.RowVer);
        return store.Decide(user.Id,id,edit.RowVer,"Publish",env.IsDevelopment(),ct);
    }
}
