using FluentValidation;
using Hrms.Domain;

namespace Hrms.Application.Features.Organisation;

public sealed record MasterRow(int Id, string Code, string Name, string? City, string? StateCode, bool IsActive, byte[] RowVer);
public sealed record MasterEdit(string Code, string Name, string? City, string? StateCode, bool IsActive, byte[]? RowVer);

public sealed class MasterValidator : AbstractValidator<MasterEdit>
{
    public MasterValidator(Master kind)
    {
        RuleFor(x => x.Code).NotEmpty().MaximumLength(20);
        RuleFor(x => x.Name).NotEmpty().MaximumLength(100);
        if (kind == Master.Location)
        {
            RuleFor(x => x.City).NotEmpty().MaximumLength(100);
            RuleFor(x => x.StateCode).NotEmpty().Matches("^[A-Z]{2}$");
        }
        else
        {
            RuleFor(x => x.City).Null();
            RuleFor(x => x.StateCode).Null();
        }
    }
}

public interface IMasters
{
    Task<Page<MasterRow>> List(int actor, Master kind, PageOptions page, bool? active, CancellationToken ct);
    Task<MasterRow> Get(int actor, Master kind, int id, CancellationToken ct);
    Task<Saved> Save(int actor, Master kind, int? id, MasterEdit data, CancellationToken ct);
}

public sealed class MasterService(IMasters store)
{
    public Task<Page<MasterRow>> List(int actor, Master kind, Listing query, CancellationToken ct) =>
        store.List(actor, kind, kind == Master.Location ? query.Validate("Name", "Code", "IsActive", "City") :
            query.Validate("Name", "Code", "IsActive"), query.IsActive, ct);

    public Task<MasterRow> Get(int actor, Master kind, int id, CancellationToken ct) =>
        store.Get(actor, kind, id, ct);

    public Task<Saved> Save(int actor, Master kind, int? id, MasterEdit data, CancellationToken ct)
    {
        new MasterValidator(kind).Check(data);
        if (id.HasValue) Validation.Version(data.RowVer);
        return store.Save(actor, kind, id, data, ct);
    }
}
