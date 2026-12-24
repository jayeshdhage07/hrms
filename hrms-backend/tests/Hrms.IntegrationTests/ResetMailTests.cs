using Hrms.Api.Security;
using Hrms.Application;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging.Abstractions;

namespace Hrms.IntegrationTests;

public sealed partial class AuthenticationTests
{
    [Fact]
    public async Task Mail_is_protected_survives_restart_and_expires_without_smtp()
    {
        var folder = Directory.CreateTempSubdirectory("hrms-queue-");
        var config = new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string,string?>
            { ["Mail:QueueDirectory"] = folder.FullName }).Build();
        var keys = new EphemeralDataProtectionProvider();
        var environment = host.Services.GetRequiredService<IWebHostEnvironment>();
        var token = Guid.NewGuid().ToString("N");
        ServiceProvider Provider() => new ServiceCollection().AddSingleton<IResetEmail>(services =>
            new ResetMail(config,NullLogger<ResetMail>.Instance,keys,environment,services,TimeProvider.System))
            .BuildServiceProvider();

        try
        {
            await using (var sender = Provider())
                await sender.GetRequiredService<IResetEmail>().Send(Other,token,default);

            var job = Assert.Single(folder.GetFiles("*.job"));
            var text = await File.ReadAllTextAsync(job.FullName);
            Assert.DoesNotContain(Other,text);
            Assert.DoesNotContain(token,text);

            async Task StartWorker(bool expired)
            {
                await using var services = Provider();
                var worker = (ResetMail)services.GetRequiredService<IResetEmail>();
                using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(5));
                await worker.StartAsync(limit.Token);
                if (expired)
                    while (File.Exists(job.FullName)) await Task.Delay(20,limit.Token);
                else await Task.Delay(100,limit.Token);
                await worker.StopAsync(limit.Token);
            }
            await StartWorker(false);
            Assert.True(File.Exists(job.FullName));
            File.SetLastWriteTimeUtc(job.FullName, DateTime.UtcNow.AddMinutes(-31));
            await StartWorker(true);
            Assert.Empty(folder.GetFiles());
        }
        finally
        {
            foreach (var file in folder.GetFiles("*.job")) file.Delete();
            folder.Delete();
        }
    }
}
