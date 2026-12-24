using Hrms.Application.Features.Exits;
using Microsoft.Data.SqlClient;

namespace Hrms.Api;

// Session and credentials procedures enforce the IST cutoff even after worker downtime.
public sealed class ExitExpiry(IServiceScopeFactory scopes,ILogger<ExitExpiry> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromMinutes(1));
        while (await timer.WaitForNextTickAsync(stoppingToken))
        {
            try
            {
                await using var scope = scopes.CreateAsyncScope();
                await scope.ServiceProvider.GetRequiredService<IExits>().Expire(stoppingToken);
            }
            catch (SqlException ex) { log.LogError("Exit session cleanup failed with database error {Number}",ex.Number); }
            catch (InvalidOperationException) { log.LogError("Exit session cleanup connection unavailable"); }
        }
    }
}
