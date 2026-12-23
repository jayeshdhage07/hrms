namespace Hrms.Application.Features.Bank;

public sealed record BankRecord(int EmployeeBankId, int EmployeeId, byte[] AccountCiphertext, string BankName,
    string Ifsc, string KeyVersion, DateTime EffectiveFrom, DateTime? EffectiveTo, byte[] RowVer);
public sealed record BankView(int Id, string? Account, string BankName, string Ifsc, DateTime EffectiveFrom,
    DateTime? EffectiveTo, byte[] RowVer);
public sealed record BankEdit(int? Id, string? Account, string BankName, string Ifsc, DateOnly EffectiveFrom,
    DateOnly? EffectiveTo, byte[]? RowVer);

public interface IBank
{
    Task<BankRecord> GetBank(int actor, int employeeId, DateOnly asOf, CancellationToken ct);
    Task<Saved> SaveBank(int actor, BankRecord row, CancellationToken ct);
}

public sealed class BankService(IBank store, IDataKeys keys)
{
    public async Task<BankView> Get(int actor, int id, DateOnly asOf, CancellationToken ct)
    {
        var row = await store.GetBank(actor, id, asOf, ct);
        using var key = await keys.Resolve(row.KeyVersion, ct);
        return new(row.EmployeeBankId, Envelope.Mask(key, id, "bank", row.AccountCiphertext), row.BankName,
            row.Ifsc, row.EffectiveFrom, row.EffectiveTo, row.RowVer);
    }

    public async Task<Saved> Save(int actor, int id, BankEdit data, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(data.BankName) || data.BankName.Length > 150 ||
            string.IsNullOrWhiteSpace(data.Ifsc) || data.Ifsc.Length > 20 || data.Id <= 0 ||
            data.Account?.Length > 128 || data.Account?.Any(c => !char.IsAsciiLetterOrDigit(c)) == true ||
            data.EffectiveFrom == default || data.EffectiveTo < data.EffectiveFrom)
            throw new RequestFailure(400);
        if (data.Id != null) Validation.Version(data.RowVer);
        else if (string.IsNullOrWhiteSpace(data.Account) || data.RowVer != null) throw new RequestFailure(400);
        var old = data.Id == null ? null : await store.GetBank(actor, id, data.EffectiveFrom, ct);
        if (old?.EmployeeBankId != data.Id || old != null && DateOnly.FromDateTime(old.EffectiveFrom) != data.EffectiveFrom)
            throw new RequestFailure(409);
        using var previous = old == null ? null : await keys.Resolve(old.KeyVersion, ct);
        using var current = await keys.Resolve(null, ct);
        var encrypted = Envelope.Replace(current, id, "bank", data.Account, previous, old?.AccountCiphertext)!;
        return await store.SaveBank(actor, new(data.Id ?? 0, id, encrypted, data.BankName, data.Ifsc,
            current.Version, data.EffectiveFrom.ToDateTime(default), data.EffectiveTo?.ToDateTime(default),
            data.RowVer ?? []), ct);
    }
}
