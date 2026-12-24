using Hrms.Application.Features;
using Hrms.Application.Features.Payroll;
using Hrms.Application.Features.Organisation;
using Hrms.Application.Features.Employees;
using Hrms.Application.Features.EmploymentHistory;
using Hrms.Application.Features.Bank;
using Hrms.Application.Features.Statutory;
using Hrms.Application.Features.Documents;
using Hrms.Infrastructure.Documents;
using Hrms.Infrastructure.Security;
using Hrms.Infrastructure.Persistence;

namespace Hrms.Api;

public static class Workforce
{
    public static void AddWorkforce(this WebApplicationBuilder builder)
    {
        var services = builder.Services;
        if (!CloudServices.Staging(builder.Configuration)) services.AddHostedService<ExitExpiry>();
        services.AddScoped<Hrms.Application.Features.Exits.IExits>(s=>s.GetRequiredService<SqlStore>());
        services.AddScoped<Hrms.Application.Features.Settlements.ISettlements>(s=>s.GetRequiredService<SqlStore>());
        services.AddScoped<Hrms.Application.Features.Reports.IReports>(s=>s.GetRequiredService<SqlStore>());
        services.AddScoped<Hrms.Application.Features.Audit.IAudit>(s=>s.GetRequiredService<SqlStore>());
        services.AddScoped<IPayrollStore>(s => s.GetRequiredService<SqlStore>());
        services.AddScoped<PayrollService>();
        services.AddSingleton(new PayrollSettings(builder.Environment.IsDevelopment(), builder.Configuration["Payroll:Tan"]));
        services.AddScoped<Hrms.Application.Features.Time.ITimeStore>(s => s.GetRequiredService<SqlStore>());
        services.AddScoped<IMasters>(s => s.GetRequiredService<SqlStore>());
        services.AddScoped<IEmployees>(s => s.GetRequiredService<SqlStore>());
        services.AddScoped<IHistory>(s => s.GetRequiredService<SqlStore>());
        services.AddScoped<IBank>(s => s.GetRequiredService<SqlStore>());
        services.AddScoped<IStatutory>(s => s.GetRequiredService<SqlStore>());
        services.AddScoped<IDocuments>(s => s.GetRequiredService<SqlStore>());
        services.AddScoped<MasterService>();
        services.AddScoped<EmployeeService>();
        services.AddScoped<HistoryService>();
        services.AddScoped<BankService>();
        services.AddScoped<StatutoryService>();
        services.AddScoped<DocumentService>();
        services.AddSingleton<IDataKeys>(new DataKeys(builder.Environment.IsDevelopment(), key => builder.Configuration[key]));
        if (CloudServices.Enabled(builder.Configuration)) return;
        var root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "HRMS", builder.Environment.EnvironmentName);
        services.AddSingleton<IDocumentStorage>(new LocalDocuments(Path.Combine(root, "documents")));
        services.AddSingleton<IFileInspector>(new WindowsFileInspector(Path.Combine(root, "quarantine")));
    }
}
