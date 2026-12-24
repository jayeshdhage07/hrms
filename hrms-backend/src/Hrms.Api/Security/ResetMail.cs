using Azure.Communication.Email;
using System.Net;
using System.Net.Mail;
using Microsoft.AspNetCore.DataProtection;
using System.Text.Json;
using Hrms.Application;

namespace Hrms.Api.Security;

// A typed registration lets test hosts remove exactly this worker without removing framework services.
public sealed class ResetMailWorker(ResetMail mail) : IHostedService
{
    public Task StartAsync(CancellationToken ct) => mail.StartAsync(ct);
    public Task StopAsync(CancellationToken ct) => mail.StopAsync(ct);
}

// Do not wait on SMTP in the public recovery endpoint or put tokens into logs or URLs sent to the server.
public sealed class ResetMail(IConfiguration config, ILogger<ResetMail> logger, IDataProtectionProvider provider,
    IWebHostEnvironment env, IServiceProvider services, TimeProvider clock) : BackgroundService, IResetEmail
{
    private readonly IDataProtector protector = provider.CreateProtector("HRMS.ResetMail.v1", env.EnvironmentName);
    private readonly string folder = config["Mail:QueueDirectory"] ?? Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "HRMS", env.EnvironmentName, "ResetMail");
    private sealed record Job(string Recipient, string Token, DateTimeOffset Expires);

    public async Task Send(string recipient, string token, CancellationToken ct)
    {
        try
        {
            Directory.CreateDirectory(folder);
            var id = Path.Combine(folder, Guid.NewGuid().ToString("N"));
            var job = new Job(recipient, token, clock.GetUtcNow().AddMinutes(30));
            await File.WriteAllBytesAsync(id + ".tmp", protector.Protect(JsonSerializer.SerializeToUtf8Bytes(job)), ct);
            File.Move(id + ".tmp", id + ".job");
        }
        catch (Exception) when (!ct.IsCancellationRequested)
        {
            logger.LogError("Cannot persist a recovery message. Check mail storage.");
        }
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        if (!ReferenceEquals(services.GetRequiredService<IResetEmail>(), this)) return;
        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                if (Directory.Exists(folder))
                    foreach (var file in Directory.EnumerateFiles(folder))
                    {
                        stoppingToken.ThrowIfCancellationRequested();
                        if (!Guid.TryParseExact(Path.GetFileNameWithoutExtension(file), "N", out _)) continue;
                        if (Path.GetExtension(file) is not (".job" or ".tmp")) continue;
                        if (File.GetLastWriteTimeUtc(file) < clock.GetUtcNow().UtcDateTime.AddMinutes(-30))
                            File.Delete(file);
                        else if (file.EndsWith(".job", StringComparison.Ordinal))
                            await Deliver(file, stoppingToken);
                    }
            }
            catch (Exception) when (!stoppingToken.IsCancellationRequested)
            {
                logger.LogError("Cannot read the recovery mail queue.");
            }
            await Task.Delay(TimeSpan.FromSeconds(15), clock, stoppingToken);
        }
    }

    private async Task Deliver(string file, CancellationToken ct)
    {
        try
        {
            var job = JsonSerializer.Deserialize<Job>(protector.Unprotect(await File.ReadAllBytesAsync(file, ct)))!;
            if (job.Expires > clock.GetUtcNow())
            {
                using var limit = CancellationTokenSource.CreateLinkedTokenSource(ct);
                limit.CancelAfter(TimeSpan.FromSeconds(12));
                var (recipient, token, _) = job;
                var origin = config["Auth:Origin"];
                if (string.IsNullOrWhiteSpace(config["Mail:From"])
                    || !Uri.TryCreate(origin, UriKind.Absolute, out var uri) || uri.Scheme != "https")
                    throw new InvalidOperationException();
                var body = $"Use this link within 30 minutes of requesting it to reset your password:\n{origin}/auth/reset-password#token={token}\n" +
                    "If you did not request this, ignore this email.";
                const string subject = "HRMS password reset";
                if (CloudServices.Enabled(config))
                {
                    var result = await services.GetRequiredService<EmailClient>().SendAsync(
                        Azure.WaitUntil.Completed, new EmailMessage(config["Mail:From"]!, recipient,
                            new EmailContent(subject) { PlainText = body }), limit.Token);
                    if (result.Value.Status != EmailSendStatus.Succeeded) throw new InvalidOperationException();
                }
                else
                {
                    if (string.IsNullOrWhiteSpace(config["Mail:Host"])) throw new InvalidOperationException();
                    using var client = new SmtpClient(config["Mail:Host"], config.GetValue("Mail:Port", 587))
                    {
                        EnableSsl = true,
                        Credentials = new NetworkCredential(config["Mail:User"], config["Mail:Password"])
                    };
                    using var message = new MailMessage(config["Mail:From"]!, recipient, subject, body);
                    await client.SendMailAsync(message, limit.Token);
                }
            }
            File.Delete(file);
        }
        catch (Exception) when (!ct.IsCancellationRequested)
        {
            logger.LogError("Recovery mail failed. Will retry until expiry. Check SMTP and HTTPS origin.");
        }
    }
}
