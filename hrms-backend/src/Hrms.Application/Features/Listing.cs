using FluentValidation;
using Hrms.Domain;

namespace Hrms.Application.Features;

public sealed record Saved(int Id, byte[] RowVer);

public sealed class Listing
{
    public string? Search { get; init; }
    public int PageNumber { get; init; } = 1;
    public int PageSize { get; init; } = 20;
    public string? Sort { get; init; }
    public bool? Descending { get; init; }
    public bool? IsActive { get; init; }
    public int? LocationId { get; init; }
    public int? DepartmentId { get; init; }
    public int? DesignationId { get; init; }
    public bool ManagersOnly { get; init; }

    public PageOptions Validate(params string[] fields)
    {
        if (Search?.Length > 100 || PageNumber < 1 || PageSize is < 1 or > 100 ||
            LocationId <= 0 || DepartmentId <= 0 || DesignationId <= 0 ||
            (Sort != null && !fields.Contains(Sort))) throw new RequestFailure(400);
        var sort = Sort ?? fields[0];
        return new(Search?.Trim(), PageNumber, PageSize, sort, Descending ?? (sort is "CreatedAtUtc" or "EffectiveFrom"));
    }
}

public sealed record PageOptions(string? Search, int PageNumber, int PageSize, string Sort, bool Descending);

public static class Validation
{
    public static void Check<T>(this IValidator<T> validator, T value)
    {
        if (!validator.Validate(value).IsValid) throw new RequestFailure(400);
    }

    public static void Version(byte[]? version)
    {
        if (version is not { Length: 8 }) throw new RequestFailure(400);
    }

    public static bool EmploymentType(string? value) => DomainEnum.IsDefined<EmploymentType>(value);
}
