using Dapper;
using Hrms.Application;
using Hrms.Application.Features;

namespace Hrms.Infrastructure.Persistence;

public sealed partial class SqlStore
{
    private async Task<Page<T>> ReadPage<T>(string procedure, int actor, PageOptions page, object filters, CancellationToken ct)
    {
        var args = new DynamicParameters(page);
        args.Add("ActorUserId", actor);
        args.AddDynamicParams(filters);
        await using var results = await db.QueryMultipleAsync(Command(procedure, args, ct));
        var total = await results.ReadSingleAsync<int>();
        return new(total, (await results.ReadAsync<T>()).ToArray());
    }

    private async Task<Saved> Change(string procedure, object args, CancellationToken ct)
    {
        var row = await db.QuerySingleAsync<(int Id, byte[] Version)>(Command(procedure, args, ct));
        return new(row.Id, row.Version);
    }
}
