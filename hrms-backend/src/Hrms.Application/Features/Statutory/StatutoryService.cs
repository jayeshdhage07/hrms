namespace Hrms.Application.Features.Statutory;

public sealed record Identity(int EmployeeId, string Gender, DateTime DateOfBirth, byte[] RowVer);
public sealed record IdentityEdit(string Gender, DateOnly DateOfBirth, byte[] RowVer);
public sealed record StatutoryRecord(int EmployeeStatutoryId, int EmployeeId, byte[]? PanCiphertext, string? AadhaarLast4,
    byte[]? UanCiphertext, byte[]? EsiCiphertext, string KeyVersion, DateTime EffectiveFrom, DateTime? EffectiveTo, byte[] RowVer);
public sealed record StatutoryView(int Id, string? Pan, string? AadhaarLast4, string? Uan, string? Esi,
    DateTime EffectiveFrom, DateTime? EffectiveTo, byte[] RowVer);
public sealed record StatutoryEdit(int? Id, string? Pan, string? AadhaarLast4, string? Uan, string? Esi,
    DateOnly EffectiveFrom, DateOnly? EffectiveTo, byte[]? RowVer);

public interface IStatutory
{
    Task<Identity> GetIdentity(int actor, int employeeId, CancellationToken ct);
    Task<Saved> UpdateIdentity(int actor, int employeeId, IdentityEdit edit, CancellationToken ct);
    Task<StatutoryRecord> GetStatutory(int actor, int employeeId, DateOnly asOf, CancellationToken ct);
    Task<Saved> SaveStatutory(int actor, StatutoryRecord row, CancellationToken ct);
}

public sealed class StatutoryService(IStatutory store, IDataKeys keys)
{
    public Task<Identity> GetIdentity(int actor, int id, CancellationToken ct) => store.GetIdentity(actor, id, ct);
    public Task<Saved> UpdateIdentity(int actor, int id, IdentityEdit data, CancellationToken ct)
    {
        Validation.Version(data.RowVer);
        if (data.Gender is not ("M" or "F" or "O") || data.DateOfBirth == default) throw new RequestFailure(400);
        return store.UpdateIdentity(actor, id, data, ct);
    }

    public async Task<StatutoryView> Get(int actor, int id, DateOnly asOf, CancellationToken ct)
    {
        var row = await store.GetStatutory(actor, id, asOf, ct);
        using var key = await keys.Resolve(row.KeyVersion, ct);
        return new(row.EmployeeStatutoryId, Envelope.Mask(key, id, "pan", row.PanCiphertext), row.AadhaarLast4,
            Envelope.Mask(key, id, "uan", row.UanCiphertext), Envelope.Mask(key, id, "esi", row.EsiCiphertext),
            row.EffectiveFrom, row.EffectiveTo, row.RowVer);
    }

    public async Task<Saved> Save(int actor, int id, StatutoryEdit data, CancellationToken ct)
    {
        var fields = new[] { data.Pan, data.Uan, data.Esi };
        if (data.Id <= 0 || data.EffectiveFrom == default || data.EffectiveTo < data.EffectiveFrom ||
            fields.Any(f => f?.Length > 128 || f?.Any(c => !char.IsAsciiLetterOrDigit(c)) == true) ||
            data.AadhaarLast4 is { Length: > 0 } a && (a.Length != 4 || !a.All(char.IsAsciiDigit)))
            throw new RequestFailure(400);
        if (data.Id != null) Validation.Version(data.RowVer);
        else if (data.RowVer != null || fields.All(string.IsNullOrEmpty) && string.IsNullOrEmpty(data.AadhaarLast4))
            throw new RequestFailure(400);
        var old = data.Id == null ? null : await store.GetStatutory(actor, id, data.EffectiveFrom, ct);
        if (old?.EmployeeStatutoryId != data.Id || old != null && DateOnly.FromDateTime(old.EffectiveFrom) != data.EffectiveFrom)
            throw new RequestFailure(409);
        using var previous = old == null ? null : await keys.Resolve(old.KeyVersion, ct);
        using var key = await keys.Resolve(null, ct);
        return await store.SaveStatutory(actor, new(data.Id ?? 0, id,
            Envelope.Replace(key, id, "pan", data.Pan, previous, old?.PanCiphertext),
            string.IsNullOrEmpty(data.AadhaarLast4) ? old?.AadhaarLast4 : data.AadhaarLast4,
            Envelope.Replace(key, id, "uan", data.Uan, previous, old?.UanCiphertext),
            Envelope.Replace(key, id, "esi", data.Esi, previous, old?.EsiCiphertext),
            key.Version, data.EffectiveFrom.ToDateTime(default), data.EffectiveTo?.ToDateTime(default),
            data.RowVer ?? []), ct);
    }
}
