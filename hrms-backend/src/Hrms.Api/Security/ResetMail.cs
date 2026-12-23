using System.Net;
using System.Net.Mail;
using System.Threading.Channels;
using Hrms.Application;

namespace Hrms.Api.Security;

// Do not wait on SMTP in the public recovery endpoint or put tokens into logs or URLs sent to the server.
public sealed class ResetMail(IConfiguration config, ILogger<ResetMail> logger) : BackgroundService, IResetEmail
{
    private readonly Channel<(string Recipient, string Token)> queue =
        Channel.CreateBounded<(string, string)>(100);

    public Task Send(string recipient, string token, CancellationToken ct)
    {
        if (!queue.Writer.TryWrite((recipient, token)))
            logger.LogError("Password recovery mail queue is full.");
        return Task.CompletedTask;
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        await foreach (var (recipient, token) in queue.Reader.ReadAllAsync(stoppingToken))
        {
            try
            {
                var origin = config["Auth:Origin"];
                if (string.IsNullOrWhiteSpace(config["Mail:Host"]) || string.IsNullOrWhiteSpace(config["Mail:From"])
                    || !Uri.TryCreate(origin, UriKind.Absolute, out var uri) || uri.Scheme != "https")
                    throw new InvalidOperationException();
                using var client = new SmtpClient(config["Mail:Host"], config.GetValue("Mail:Port", 587))
                {
                    EnableSsl = true,
                    Credentials = new NetworkCredential(config["Mail:User"], config["Mail:Password"])
                };
                using var message = new MailMessage(config["Mail:From"]!, recipient, "HRMS password reset",
                    $"Use this link within 30 minutes to reset your password:\n{origin}/auth/reset-password#token={token}\n" +
                    "If you did not request this, ignore this email.");
                await client.SendMailAsync(message, stoppingToken);
            }
            catch (Exception) when (!stoppingToken.IsCancellationRequested)
            {
                logger.LogError("Password recovery mail failed. Check SMTP and HTTPS origin configuration.");
            }
        }
    }
}
