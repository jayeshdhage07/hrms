using System.Data;
using System.Text.Json;
using Dapper;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Exits;
using Hrms.Application.Features.Settlements;
using Hrms.Application.Features.Reports;
using Hrms.Application.Features.Audit;
using Microsoft.Data.SqlClient;

namespace Hrms.Infrastructure.Persistence;

public sealed partial class SqlStore : IExits,ISettlements,IReports,IAudit
{
    public Task<Page<SeparationRow>> Separation(int actor, int? id, PageOptions page, CancellationToken ct) =>
        PayPage<SeparationRow>("hr.usp_Separation_Page",actor,page,id,ct);

    public Task<Page<ChecklistRow>> Checklist(int actor, int? id, PageOptions page, CancellationToken ct) =>
        PayPage<ChecklistRow>("hr.usp_Checklist_Page",actor,page,id,ct);

    public Task<Page<OwnerRow>> Owner(int actor, int? id, PageOptions page, CancellationToken ct) =>
        PayPage<OwnerRow>("hr.usp_Owner_Page",actor,page,id,ct);

    public Task<Page<ExitPolicyRow>> ExitPolicy(int actor, PageOptions page, CancellationToken ct) =>
        PayPage<ExitPolicyRow>("hr.usp_ExitPolicy_Page",actor,page,null,ct);

    public Task Expire(CancellationToken ct) => db.ExecuteAsync(Command("auth.usp_Separation_Expire",new {},ct));
    public Task<Saved> Policy(int actor,ExitPolicyEdit edit,CancellationToken ct) =>
        Change("hr.usp_ExitPolicy_Create",PayArgs(actor,edit),ct);
    public Task<Saved> Submit(int actor,int? employeeId,Resignation edit,CancellationToken ct) =>
        Change("hr.usp_Separation_Save",new {ActorUserId=actor,Action="Submit",employeeId,edit.RequestDate,edit.Proposed},ct);
    public Task<Saved> DecideExit(int actor,int id,string action,int? itemId,ExitDecision edit,CancellationToken ct) =>
        Change("hr.usp_Separation_Save",new {ActorUserId=actor,id,action,itemId,edit.RowVer,edit.LastDay,edit.Note,
            edit.Recovery,Owners=JsonSerializer.Serialize(edit.Owners??[]),edit.Name,edit.AssignedUserId},ct);

    public async Task<Saved> Calculate(int actor,int id,SettlementEdit edit,bool development,CancellationToken ct)
    {
        if (db.State!=ConnectionState.Open) await db.OpenAsync(ct);
        await using var local = transaction==null ? (SqlTransaction)await db.BeginTransactionAsync(ct) : null;
        CommandDefinition Proc(string name,object args) => new(name,args,transaction??local,
            commandType:CommandType.StoredProcedure,cancellationToken:ct);
        var args = PayArgs(actor,new {edit.RowVer,Purpose="Calculate"},id);
        args.Add("Payload",dbType:DbType.String,direction:ParameterDirection.Output,size:-1);
        await db.ExecuteAsync(Proc("pay.usp_Final_Source",args));
        var inputs = args.Get<string>("Payload");
        var source = JsonSerializer.Deserialize<FinalInput>(inputs,new JsonSerializerOptions{RespectRequiredConstructorParameters=true})!;
        var result = Settlement.Calculate(source,edit,development);
        var row = await db.QuerySingleAsync<(int Id,byte[] Version)>(Proc("pay.usp_Final_Save",
            new {ActorUserId=actor,id,edit.RowVer,inputs,Result=JsonSerializer.Serialize(result),AllowProvisional=development}));
        if (local!=null) await local.CommitAsync(ct);
        return new(row.Id,row.Version);
    }

    public Task<Saved> Decide(int actor,int id,byte[] rowVer,string action,bool development,CancellationToken ct) =>
        Change("pay.usp_Final_Decide",new {ActorUserId=actor,id,rowVer,action,AllowProvisional=development},ct);

    public async Task<SettlementView> Read(int actor,int id,bool statement,CancellationToken ct)
    {
        var row = await db.QuerySingleAsync<(int Id,string Stage,string Result,byte[] RowVer,bool IsMaker)>(
            Command("pay.usp_Final_Read",new {ActorUserId=actor,id,statement},ct));
        return new(row.Id,row.Stage,JsonSerializer.Deserialize<SettlementResult>(row.Result)!,row.RowVer,row.IsMaker);
    }

    private async Task<Page<T>> QueryRows<T>(string proc,object parameters,CancellationToken ct)
    {
        await using var rows = await db.QueryMultipleAsync(Command(proc,parameters,ct));
        var count = await rows.ReadSingleAsync<int>();
        return new(count,(await rows.ReadAsync<T>()).ToArray());
    }

    public async Task<Card[]> Dashboard(int actor,CancellationToken ct) =>
        (await db.QueryAsync<Card>(Command("hr.usp_Dashboard_Read",new {ActorUserId=actor},ct))).ToArray();

    public Task<Page<ReportRow>> Report(int actor,string kind,ReportQuery query,bool export,CancellationToken ct) =>
        QueryRows<ReportRow>("hr.usp_Report_Page",new {ActorUserId=actor,kind,query.FromDate,query.ToDate,
            query.PageNumber,query.PageSize,query.Search,export},ct);

    public async IAsyncEnumerable<ReportRow> Export(int actor,string kind,ReportQuery query,
        [System.Runtime.CompilerServices.EnumeratorCancellation] CancellationToken ct)
    {
        await using var rows = await db.QueryMultipleAsync(Command("hr.usp_Report_Page",new {
            ActorUserId=actor,kind,query.FromDate,query.ToDate,query.PageNumber,query.PageSize,query.Search,Export=true},ct));
        _ = await rows.ReadSingleAsync<int>();
        await foreach (var row in rows.ReadUnbufferedAsync<ReportRow>().WithCancellation(ct))
            yield return row;
    }

    public Task<Page<AuditEvent>> Events(int actor,AuditQuery query,long? id,CancellationToken ct) =>
        QueryRows<AuditEvent>("audit.usp_Event_Page",new {ActorUserId=actor,query.PageNumber,query.PageSize,
            query.FromDate,query.ToDate,query.Search,query.UserId,id},ct);
}
