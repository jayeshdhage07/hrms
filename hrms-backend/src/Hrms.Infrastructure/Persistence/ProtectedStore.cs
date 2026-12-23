using Dapper;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Bank;
using Hrms.Application.Features.Statutory;

namespace Hrms.Infrastructure.Persistence;

public sealed partial class SqlStore : IBank, IStatutory
{
    public Task<Identity> GetIdentity(int actor, int employeeId, CancellationToken ct) =>
        db.QuerySingleAsync<Identity>(Command("hr.usp_EmployeeIdentity_Get", new { ActorUserId = actor, employeeId }, ct));

    public Task<Saved> UpdateIdentity(int actor, int employeeId, IdentityEdit edit, CancellationToken ct) =>
        Change("hr.usp_EmployeeIdentity_Update", new { ActorUserId = actor, employeeId,
            edit.RowVer, edit.Gender, DateOfBirth = edit.DateOfBirth.ToDateTime(default) }, ct);

    public Task<BankRecord> GetBank(int actor, int employeeId, DateOnly asOf, CancellationToken ct) =>
        db.QuerySingleAsync<BankRecord>(Command("hr.usp_EmployeeBank_Get", new { ActorUserId = actor,
            employeeId, AsOf = asOf.ToDateTime(default) }, ct));

    public Task<Saved> SaveBank(int actor, BankRecord row, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, row.EmployeeId, row.BankName, row.Ifsc,
            row.AccountCiphertext, row.KeyVersion, row.EffectiveFrom, row.EffectiveTo });
        if (row.EmployeeBankId == 0) return Change("hr.usp_EmployeeBank_Create", args, ct);
        args.AddDynamicParams(new { row.EmployeeBankId, row.RowVer });
        return Change("hr.usp_EmployeeBank_Update", args, ct);
    }

    public Task<StatutoryRecord> GetStatutory(int actor, int employeeId, DateOnly asOf, CancellationToken ct) =>
        db.QuerySingleAsync<StatutoryRecord>(Command("hr.usp_EmployeeStatutory_Get", new { ActorUserId = actor,
            employeeId, AsOf = asOf.ToDateTime(default) }, ct));

    public Task<Saved> SaveStatutory(int actor, StatutoryRecord row, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, row.EmployeeId, row.PanCiphertext, row.AadhaarLast4,
            row.UanCiphertext, row.EsiCiphertext, row.KeyVersion, row.EffectiveFrom, row.EffectiveTo });
        if (row.EmployeeStatutoryId == 0) return Change("hr.usp_EmployeeStatutory_Create", args, ct);
        args.AddDynamicParams(new { row.EmployeeStatutoryId, row.RowVer });
        return Change("hr.usp_EmployeeStatutory_Update", args, ct);
    }
}
