using System.Data;
using System.Text.Json;
using Dapper;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Payroll;
using Microsoft.Data.SqlClient;

namespace Hrms.Infrastructure.Persistence;

public sealed partial class SqlStore : IPayrollStore
{
    private async Task<Page<T>> PayPage<T>(string procedure, int actor, PageOptions page, int? id, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId=actor, page.PageNumber, page.PageSize, page.Search });
        if (id != null) args.Add("Id",id);
        await using var rows = await db.QueryMultipleAsync(Command(procedure,args,ct));
        var count = await rows.ReadSingleAsync<int>();
        return new(count,(await rows.ReadAsync<T>()).ToArray());
    }

    public Task<Page<ComponentRow>> ComponentPage(int actor, PageOptions page, CancellationToken ct) =>
        PayPage<ComponentRow>("pay.usp_Component_Page",actor,page,null,ct);

    public Task<Page<StructureRow>> StructurePage(int actor, PageOptions page, CancellationToken ct) =>
        PayPage<StructureRow>("pay.usp_Structure_Page",actor,page,null,ct);

    public Task<Page<SalaryRow>> SalaryPage(int actor, PageOptions page, CancellationToken ct) =>
        PayPage<SalaryRow>("pay.usp_Salary_Page",actor,page,null,ct);

    public Task<Page<TaxRow>> TaxPage(int actor, PageOptions page, CancellationToken ct) =>
        PayPage<TaxRow>("pay.usp_Tax_Page",actor,page,null,ct);

    public Task<Page<RunRow>> RunPage(int actor, PageOptions page, CancellationToken ct) =>
        PayPage<RunRow>("pay.usp_Run_Page",actor,page,null,ct);

    public Task<Page<MemberRow>> MemberPage(int actor, int id, PageOptions page, CancellationToken ct) =>
        PayPage<MemberRow>("pay.usp_Member_Page",actor,page,id,ct);

    public Task<Page<PayslipRow>> PayslipPage(int actor, PageOptions page, CancellationToken ct) =>
        PayPage<PayslipRow>("pay.usp_Payslip_Page",actor,page,null,ct);

    private static DynamicParameters PayArgs(int actor, object body, int? id = null, string key = "Id")
    {
        var parameters = new DynamicParameters(body);
        parameters.Add("ActorUserId",actor);
        if (id != null) parameters.Add(key,id);
        return parameters;
    }

    public Task<Saved> Component(int actor, ComponentEdit edit, CancellationToken ct) =>
        Change("pay.usp_Component_Create",PayArgs(actor, edit),ct);

    public Task<Saved> Structure(int actor, StructureEdit edit, CancellationToken ct) =>
        Change("pay.usp_Structure_Create",PayArgs(actor, new { edit.Name, Lines = JsonSerializer.Serialize(edit.Lines) }),ct);

    public Task<Saved> Salary(int actor, SalaryEdit edit, CancellationToken ct) =>
        Change("pay.usp_Salary_Create",PayArgs(actor, edit),ct);

    public Task Close(int actor, int id, SalaryEnd edit, CancellationToken ct) =>
        db.ExecuteAsync(Command("pay.usp_Salary_Close",PayArgs(actor, edit, id),ct));

    public Task<Saved> Declare(int actor, TaxEdit edit, CancellationToken ct) =>
        Change("pay.usp_Tax_Submit",PayArgs(actor, edit),ct);

    public Task<Saved> SubmitFor(int actor, int id, TaxEdit edit, CancellationToken ct) =>
        Change("pay.usp_Tax_Submit",PayArgs(actor, edit, id, "EmployeeId"),ct);

    public Task Review(int actor, int id, TaxReview edit, CancellationToken ct) =>
        db.ExecuteAsync(Command("pay.usp_Tax_Review",PayArgs(actor, edit, id),ct));

    public Task<Saved> Draft(int actor, DraftEdit edit, CancellationToken ct) =>
        Change("pay.usp_Run_Create",PayArgs(actor, new { edit.Month, edit.PaymentDate, Employees = JsonSerializer.Serialize(edit.Employees) }),ct);

    public Task<Saved> Adjust(int actor, int id, PayAdjustmentEdit edit, CancellationToken ct) =>
        Change("pay.usp_Run_Adjust",PayArgs(actor, edit, id),ct);

    public Task Deposit(int actor, int id, DepositEdit edit, CancellationToken ct) =>
        db.ExecuteAsync(Command("pay.usp_Deposit_Create",PayArgs(actor, edit, id),ct));

    public Task<Saved> Approve(int actor, int id, Transition edit, bool allowProvisional, CancellationToken ct) =>
        Change("pay.usp_Run_Transition",PayArgs(actor, new { edit.RowVer, edit.Reason, Action = "Approve", allowProvisional }, id),ct);

    public Task<Saved> Withdraw(int actor, int id, Transition edit, CancellationToken ct) =>
        Change("pay.usp_Run_Transition",PayArgs(actor, new { edit.RowVer, edit.Reason, Action = "Withdraw" }, id),ct);

    public Task<Saved> Lock(int actor, int id, Transition edit, bool allowProvisional, CancellationToken ct) =>
        Change("pay.usp_Run_Transition",PayArgs(actor, new { edit.RowVer, edit.Reason, Action = "Lock", allowProvisional }, id),ct);

    public Task<Saved> Publish(int actor, int id, Transition edit, bool allowProvisional, CancellationToken ct) =>
        Change("pay.usp_Run_Transition",PayArgs(actor, new { edit.RowVer, edit.Reason, Action = "Publish", allowProvisional }, id),ct);

    public async Task<Saved> Calculate(int actor, int id, byte[] version, Func<PayInput,Task<Batch>> compute, CancellationToken ct)
    {
        if (db.State != ConnectionState.Open) await db.OpenAsync(ct);
        await using var local = transaction == null ? (SqlTransaction)await db.BeginTransactionAsync(ct) : null;
        CommandDefinition Proc(string name, object args) => new(name,args,transaction ?? local,
            commandType:CommandType.StoredProcedure,cancellationToken:ct);
        var source = PayArgs(actor,new { RowVer=version, Purpose="Calculate" },id);
        source.Add("Payload",dbType:DbType.String,direction:ParameterDirection.Output,size:-1);
        await db.ExecuteAsync(Proc("pay.usp_Run_Source",source));
        var json = source.Get<string>("Payload");
        PayInput input;
        try
        {
            input = JsonSerializer.Deserialize<PayInput>(json, new JsonSerializerOptions
                { RespectRequiredConstructorParameters=true, RespectNullableAnnotations=true })!;
        }
        catch (JsonException) { throw new PayrollIssue("Incomplete payroll inputs or policy."); }
        var batch = await compute(input);
        var result = await db.QuerySingleAsync<(int Id,byte[] Version)>(Proc("pay.usp_Run_Calculate",
            new { ActorUserId=actor, Id=id, RowVer=version, Inputs=json,
                Results=JsonSerializer.Serialize(batch.Results), batch.AdminCharge }));
        if (local != null) await local.CommitAsync(ct);
        return new(result.Id,result.Version);
    }

    public async Task<OutputRow[]> Output(int actor,int id,string kind,CancellationToken ct) =>
        (await db.QueryAsync<OutputRow>(Command("pay.usp_Output_Read",new { ActorUserId=actor,Id=id,Kind=kind },ct))).ToArray();
}
