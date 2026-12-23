namespace Hrms.Application.Features.Payroll;

public sealed record PayrollSettings(bool Development, string? Tan);

public sealed class PayrollService(IPayrollStore store, IDataKeys keys, PayrollSettings settings)
{
    public Task<Saved> Calculate(int actor,int id,Transition edit,CancellationToken ct)
    {
        Validation.Version(edit.RowVer);
        return store.Calculate(actor,id,edit.RowVer,input => Prepare(input,ct),ct);
    }

    private async Task<Batch> Prepare(PayInput input,CancellationToken ct)
    {
        if (!settings.Development && (!input.IsVerified || string.IsNullOrWhiteSpace(input.Employer)
            || settings.Tan is not {Length:10}))
            throw new PayrollIssue("Verified policy, employer and TAN are required outside development.");
        var masks = new Dictionary<int,Masked>();
        foreach (var p in input.People)
        {
            if (p.Banks.Length != 1 || p.Identities.Length != 1)
                throw new PayrollIssue("Each employee needs one active bank and statutory record on the payment date.");
            var bank = p.Banks[0];
            var ids = p.Identities[0];
            using var bankKey = await keys.Resolve(bank.KeyVersion,ct);
            using var key = await keys.Resolve(ids.KeyVersion,ct);
            var pan = Envelope.Mask(key,p.EmployeeId,"pan",ids.PanCiphertext) ?? throw new PayrollIssue("PAN required.");
            masks.Add(p.EmployeeId,new(Envelope.Mask(bankKey,p.EmployeeId,"bank",bank.AccountCiphertext)!,pan,
                Envelope.Mask(key,p.EmployeeId,"uan",ids.UanCiphertext),Envelope.Mask(key,p.EmployeeId,"esi",ids.EsiCiphertext),
                settings.Tan is {Length:10} tan ? "******"+tan[^4..] : null));
        }
        return PayrollMath.Calculate(input,masks);
    }
}
