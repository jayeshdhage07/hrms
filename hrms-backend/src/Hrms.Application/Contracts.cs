using Hrms.Domain;

namespace Hrms.Application;

public sealed record Credentials(int UserId, string PasswordHash, string Email);
public sealed record Session(Profile Profile, Guid FamilyId, DateTime VerifiedAtUtc);
public sealed record Authenticator(byte[] SecretEnvelope, string KeyVersion);
public interface IPasswordScreen { void Check(string password); }
public sealed record SignIn(Session Session, string RefreshToken);
public sealed record Page<T>(int Total, IReadOnlyList<T> Items);
public sealed record Paging(int PageNumber = 1, int PageSize = 20);
public sealed class RequestFailure(int status) : Exception
{
    public int Status { get; } = status;
}

public interface ISessions
{
    Task<Credentials?> Credentials(string? email, int? actor, CancellationToken ct);
    Task<Authenticator?> Factor(int userId, CancellationToken ct);
    Task<bool> Finish(Credentials account, Guid family, byte[] tokenHash, DateTime expires, long? step,
        byte[]? recovery, Authenticator? enroll, string[]? codes, CancellationToken ct);
    Task Login(Credentials account, bool succeeded, byte[] hash, Guid family, DateTime expires, CancellationToken ct);
    Task<Session?> Get(int userId, Guid? family, byte[]? hash, CancellationToken ct);
    Task<int?> Rotate(byte[] previous, byte[] next, DateTime expires, CancellationToken ct);
    Task Revoke(byte[] hash, CancellationToken ct);
    Task<string?> RequestReset(string email, byte[] hash, CancellationToken ct);
    Task SetPassword(string passwordHash, Credentials? current, byte[]? reset, CancellationToken ct);
    Task Bootstrap(string email, string passwordHash, CancellationToken ct);
}

public interface IAccess
{
    Task<Page<Account>> Users(int actor, Paging page, int? id, CancellationToken ct);
    Task<Page<Role>> Roles(int actor, Paging page, int? id, CancellationToken ct);
    Task<Page<Permission>> Permissions(int actor, Paging page, CancellationToken ct);
    Task<int> Create(int actor, NewAccount account, string hash, CancellationToken ct);
    Task Update(int actor, int id, AccountEdit edit, CancellationToken ct);
    Task RevokeSessions(int actor, int id, CancellationToken ct);
    Task<int> CreateRole(int actor, string name, CancellationToken ct);
    Task SetRoles(int actor, int id, RoleAssignment edit, CancellationToken ct);
    Task SetPermissions(int actor, int id, PermissionAssignment edit, CancellationToken ct);
}

public interface IPasswords
{
    string Hash(string password);
    bool Verify(string hash, string password);
}

public interface IResetEmail
{
    Task Send(string recipient, string token, CancellationToken ct);
}
