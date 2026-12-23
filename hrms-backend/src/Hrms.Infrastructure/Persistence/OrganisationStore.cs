using Dapper;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Domain;
using Hrms.Application.Features.Organisation;

namespace Hrms.Infrastructure.Persistence;

public sealed partial class SqlStore : IMasters
{
    public Task<Page<MasterRow>> List(int actor, Master kind, PageOptions page, bool? active, CancellationToken ct) =>
        ReadPage<MasterRow>($"org.usp_{kind}_Page", actor, page, new { IsActive = active }, ct);

    public async Task<MasterRow> Get(int actor, Master kind, int id, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor });
        args.Add(kind + "Id", id);
        var command = Command($"org.usp_{kind}_Get", args, ct);
        if (kind == Master.Location)
        {
            var r = await db.QuerySingleOrDefaultAsync<(int, string, string, string, string, bool, byte[])>(command);
            if (r.Item1 == 0) throw new RequestFailure(404);
            return new(r.Item1, r.Item2, r.Item3, r.Item4, r.Item5, r.Item6, r.Item7);
        }
        var row = await db.QuerySingleOrDefaultAsync<(int, string, string, bool, byte[])>(command);
        if (row.Item1 == 0) throw new RequestFailure(404);
        return new(row.Item1, row.Item2, row.Item3, null, null, row.Item4, row.Item5);
    }

    public Task<Saved> Save(int actor, Master kind, int? id, MasterEdit data, CancellationToken ct)
    {
        var args = new DynamicParameters(new { ActorUserId = actor, data.Code, data.Name, data.IsActive });
        if (kind == Master.Location) args.AddDynamicParams(new { data.City, data.StateCode });
        if (id.HasValue)
        {
            args.Add(kind + "Id", id);
            args.Add("RowVer", data.RowVer);
        }
        return Change($"org.usp_{kind}_" + (id.HasValue ? "Update" : "Create"), args, ct);
    }
}
