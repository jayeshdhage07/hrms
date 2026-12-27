using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Payroll;
using Hrms.Domain;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace Hrms.Api.Controllers;

[RecentAuthentication]
[ApiController, Route("api/v1/payroll"), ResponseCache(NoStore=true, Location=ResponseCacheLocation.None)]
public sealed class PayrollController(IPayrollStore store, PayrollService service, PayrollSettings settings, CurrentUser current) : ControllerBase
{
    [HttpGet("components"), Authorize(Policy="Payroll.Configure")]
    public Task<Page<ComponentRow>> ComponentPage([FromQuery] Listing query,CancellationToken ct) =>
        store.ComponentPage(current.Id,query.Validate("Id"),ct);

    [HttpGet("structures"), Authorize(Policy="Payroll.Configure")]
    public Task<Page<StructureRow>> StructurePage([FromQuery] Listing query,CancellationToken ct) =>
        store.StructurePage(current.Id,query.Validate("Id"),ct);

    [HttpGet("salaries"), Authorize(Policy="Salary.Manage")]
    public Task<Page<SalaryRow>> SalaryPage([FromQuery] Listing query,CancellationToken ct) =>
        store.SalaryPage(current.Id,query.Validate("Id"),ct);

    [HttpGet("declarations"), Authorize(Policy="Tax.Read")]
    public Task<Page<TaxRow>> TaxPage([FromQuery] Listing query,CancellationToken ct) =>
        store.TaxPage(current.Id,query.Validate("Id"),ct);

    [HttpGet("runs"), Authorize(Policy="Payroll.Read")]
    public Task<Page<RunRow>> RunPage([FromQuery] Listing query,CancellationToken ct) =>
        store.RunPage(current.Id,query.Validate("Id"),ct);

    [HttpGet("runs/{id:int:min(1)}/members"), Authorize(Policy="Payroll.Read")]
    public Task<Page<MemberRow>> MemberPage(int id, [FromQuery] Listing query,CancellationToken ct) =>
        store.MemberPage(current.Id,id,query.Validate("Id"),ct);

    [HttpGet("payslips"), Authorize(Policy="Payslip.Read")]
    public Task<Page<PayslipRow>> PayslipPage([FromQuery] Listing query,CancellationToken ct) =>
        store.PayslipPage(current.Id,query.Validate("Id"),ct);

    [HttpPost("components"), Authorize(Policy="Payroll.Configure")]
    public async Task<IActionResult> Component(ComponentEdit edit,CancellationToken ct)
    {
        PayrollValidation.Check(edit);
        var saved = await store.Component(current.Id,edit,ct);
        return StatusCode(201,saved);
    }

    [HttpPost("structures"), Authorize(Policy="Payroll.Configure")]
    public async Task<IActionResult> Structure(StructureEdit edit,CancellationToken ct)
    {
        PayrollValidation.Check(edit);
        var saved = await store.Structure(current.Id,edit,ct);
        return StatusCode(201,saved);
    }

    [HttpPost("salaries"), Authorize(Policy="Salary.Manage")]
    public async Task<IActionResult> Salary(SalaryEdit edit,CancellationToken ct)
    {
        PayrollValidation.Check(edit);
        var saved = await store.Salary(current.Id,edit,ct);
        return StatusCode(201,saved);
    }

    [HttpPost("salaries/{id:int:min(1)}/close"), Authorize(Policy="Salary.Manage")]
    public async Task<IActionResult> Close(int id, SalaryEnd edit,CancellationToken ct)
    {
        PayrollValidation.Check(edit);
        await store.Close(current.Id,id,edit,ct);
        return NoContent();
    }

    [HttpPost("declarations"), Authorize(Policy="Tax.Submit")]
    public async Task<IActionResult> Declare(TaxEdit edit,CancellationToken ct)
    {
        PayrollValidation.Check(edit);
        var saved = await store.Declare(current.Id,edit,ct);
        return StatusCode(201,saved);
    }

    [HttpPost("declarations/employee/{id:int:min(1)}"), Authorize(Policy="Tax.Review")]
    public async Task<IActionResult> SubmitFor(int id, TaxEdit edit,CancellationToken ct)
    {
        PayrollValidation.Check(edit);
        var saved = await store.SubmitFor(current.Id,id,edit,ct);
        return StatusCode(201,saved);
    }

    [HttpPost("declarations/{id:int:min(1)}/review"), Authorize(Policy="Tax.Review")]
    public async Task<IActionResult> Review(int id, TaxReview edit,CancellationToken ct)
    {
        PayrollValidation.Check(edit);
        await store.Review(current.Id,id,edit,ct);
        return NoContent();
    }

    [HttpPost("runs"), Authorize(Policy="Payroll.Prepare")]
    public async Task<IActionResult> Draft(DraftEdit edit,CancellationToken ct)
    {
        PayrollValidation.Check(edit);
        var saved = await store.Draft(current.Id,edit,ct);
        return StatusCode(201,saved);
    }

    [HttpPost("runs/{id:int:min(1)}/adjust"), Authorize(Policy="Payroll.Prepare")]
    public async Task<IActionResult> Adjust(int id, PayAdjustmentEdit edit,CancellationToken ct)
    {
        PayrollValidation.Check(edit);
        var saved = await store.Adjust(current.Id,id,edit,ct);
        return Ok(saved);
    }

    [HttpPost("runs/{id:int:min(1)}/deposit"), Authorize(Policy="Tax.Review")]
    public async Task<IActionResult> Deposit(int id, DepositEdit edit,CancellationToken ct)
    {
        PayrollValidation.Check(edit);
        await store.Deposit(current.Id,id,edit,ct);
        return NoContent();
    }

    [HttpPost("runs/{id:int:min(1)}/approve"), Authorize(Policy="Payroll.Approve")]
    public async Task<IActionResult> Approve(int id, Transition edit,CancellationToken ct)
    {
        PayrollValidation.Check(edit);
        var saved = await store.Approve(current.Id,id,edit,settings.Development,ct);
        return Ok(saved);
    }

    [HttpPost("runs/{id:int:min(1)}/withdraw"), Authorize(Policy="Payroll.Approve")]
    public async Task<IActionResult> Withdraw(int id, Transition edit,CancellationToken ct)
    {
        PayrollValidation.Check(edit);
        var saved = await store.Withdraw(current.Id,id,edit,ct);
        return Ok(saved);
    }

    [HttpPost("runs/{id:int:min(1)}/lock"), Authorize(Policy="Payroll.Approve")]
    public async Task<IActionResult> Lock(int id, Transition edit,CancellationToken ct)
    {
        PayrollValidation.Check(edit);
        var saved = await store.Lock(current.Id,id,edit,settings.Development,ct);
        return Ok(saved);
    }

    [HttpPost("runs/{id:int:min(1)}/publish"), Authorize(Policy="Payslip.Publish")]
    public async Task<IActionResult> Publish(int id, Transition edit,CancellationToken ct)
    {
        PayrollValidation.Check(edit);
        var saved = await store.Publish(current.Id,id,edit,settings.Development,ct);
        return Ok(saved);
    }

    [HttpPost("runs/{id:int:min(1)}/calculate"), Authorize(Policy="Payroll.Prepare")]
    public Task<Saved> Calculate(int id,Transition edit,CancellationToken ct) =>
        service.Calculate(current.Id,id,edit,ct);

    [HttpGet("payslips/{id:int:min(1)}"), Authorize(Policy="Payslip.Read"), EnableRateLimiting("export")]
    public async Task<IActionResult> Pdf(int id,CancellationToken ct) =>
        File(PayrollFiles.Pdf((await store.Output(current.Id,id,"Pdf",ct)).Single()),"application/pdf",$"payslip-{id}.pdf");

    [HttpGet("runs/{id:int:min(1)}/bank"), Authorize(Policy="Payroll.Export"), EnableRateLimiting("export")]
    public Task<IActionResult> Bank(int id,CancellationToken ct) => Export(id,"Bank",ct);

    [HttpGet("runs/{id:int:min(1)}/registers/{kind}"), Authorize(Policy="Report.Payroll"), EnableRateLimiting("export")]
    public Task<IActionResult> Register(int id,string kind,CancellationToken ct) =>
        DomainEnum.IsDefined<RegisterKind>(kind)
            ? Export(id,kind,ct) : throw new RequestFailure(400);

    private async Task<IActionResult> Export(int id,string kind,CancellationToken ct)
    {
        var rows = await store.Output(current.Id,id,kind,ct);
        return File(PayrollFiles.Csv(rows,kind),"text/csv; charset=utf-8",$"{kind}-{id}.csv");
    }
}
