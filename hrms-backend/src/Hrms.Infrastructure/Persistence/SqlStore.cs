using System.Data;
using System.Text.Json;
using Dapper;
using Hrms.Application;
using Hrms.Domain;
using Microsoft.Data.SqlClient;

namespace Hrms.Infrastructure.Persistence;

// A scoped connection is opened lazily by Dapper. Integration tests supply a rollback transaction.
public sealed partial class SqlStore(SqlConnection db, SqlTransaction? transaction = null) : ISessions, IAccess
{
    private CommandDefinition Command(string procedure, object args, CancellationToken ct) =>
        new(procedure, args, transaction, commandType: CommandType.StoredProcedure, cancellationToken: ct);

    private Task Execute(string name, object args, CancellationToken ct) =>
        db.ExecuteAsync(Command("auth.usp_" + name, args, ct));

    public Task Bootstrap(string email, string passwordHash, CancellationToken ct) =>
        db.ExecuteAsync(Command("dbo.usp_Administrator_Bootstrap", new { email, passwordHash }, ct));

    public Task<Credentials?> Credentials(string? email, int? actor, CancellationToken ct) =>
        db.QuerySingleOrDefaultAsync<Credentials>(Command("auth.usp_User_Credentials",
            new { email, ActorUserId = actor }, ct));

    public Task Login(Credentials account, bool succeeded, byte[] hash, Guid family, DateTime expires, CancellationToken ct) =>
        Execute("Session_Login", new { account.UserId, VerifiedHash = account.PasswordHash, succeeded,
            TokenHash = hash, FamilyId = family, ExpiresAtUtc = expires }, ct);

    public Task<Authenticator?> Factor(int userId, CancellationToken ct) =>
        db.QuerySingleOrDefaultAsync<Authenticator>(Command("auth.usp_Authenticator_Get", new { userId }, ct));

    public Task<bool> Finish(Credentials account, Guid family, byte[] tokenHash, DateTime expires, long? step,
        byte[]? recovery, Authenticator? enroll, string[]? codes, CancellationToken ct) =>
        db.QuerySingleAsync<bool>(Command("auth.usp_Authenticator_Finish", new { account.UserId,
            VerifiedHash = account.PasswordHash, FamilyId = family, tokenHash, ExpiresAtUtc = expires, step,
            RecoveryHash = recovery, SecretEnvelope = enroll?.SecretEnvelope, KeyVersion = enroll?.KeyVersion,
            Codes = codes == null ? null : JsonSerializer.Serialize(codes) }, ct));

    private sealed record Subject(int UserId, string Email, int? EmployeeId, Guid FamilyId, DateTime VerifiedAtUtc);

    public async Task<Session?> Get(int userId, Guid? family, byte[]? hash, CancellationToken ct)
    {
        await using var results = await db.QueryMultipleAsync(Command("auth.usp_Session_Get",
            new { userId, FamilyId = family, TokenHash = hash }, ct));
        var subject = await results.ReadSingleOrDefaultAsync<Subject>();
        if (subject is null) return null;
        var roles = await results.ReadAsync<string>();
        var grants = await results.ReadAsync<(string Code, string DataScope)>();
        return new Session(new Profile(userId, subject.Email, subject.EmployeeId, roles.ToArray(),
            grants.Select(g => new Grant(g.Code, g.DataScope)).ToArray()), subject.FamilyId, subject.VerifiedAtUtc);
    }

    public async Task<int?> Rotate(byte[] previous, byte[] next, DateTime expires, CancellationToken ct)
    {
        var result = await db.QuerySingleAsync<(string Status, int? UserId)>(Command("auth.usp_RefreshToken_Rotate",
            new { OldTokenHash = previous, NewTokenHash = next, ExpiresAtUtc = expires }, ct));
        return result.Status == "Ok" ? result.UserId : null;
    }

    public Task Revoke(byte[] hash, CancellationToken ct) =>
        Execute("RefreshToken_Revoke", new { TokenHash = hash }, ct);

    public Task<string?> RequestReset(string email, byte[] hash, CancellationToken ct) =>
        db.QuerySingleOrDefaultAsync<string>(Command("auth.usp_Password_RequestReset",
            new { email, TokenHash = hash }, ct));

    public Task SetPassword(string passwordHash, Credentials? current, byte[]? reset, CancellationToken ct) =>
        Execute("Password_Set", new { passwordHash, ActorUserId = current?.UserId,
            VerifiedHash = current?.PasswordHash, TokenHash = reset }, ct);

    private async Task<Page<T>> Search<TRow, T>(string entity, int actor, Paging page, int? id,
        Func<TRow, T> map, CancellationToken ct)
    {
        await using var results = await db.QueryMultipleAsync(Command($"auth.usp_{entity}_Search",
            new { ActorUserId = actor, page.PageNumber, page.PageSize, id }, ct));
        var total = await results.ReadSingleAsync<int>();
        var rows = await results.ReadAsync<TRow>();
        return new Page<T>(total, rows.Select(map).ToArray());
    }

    private sealed record UserRow(int UserId, string Email, int? EmployeeId, bool IsActive, byte[] RowVer, string? Memberships);
    private sealed record RoleRow(int RoleId, string Name, byte[] RowVer, string? Grants);

    public Task<Page<Account>> Users(int actor, Paging page, int? id, CancellationToken ct) =>
        Search<UserRow, Account>("User", actor, page, id, u =>
            new Account(u.UserId, u.Email, u.EmployeeId, u.IsActive, u.RowVer,
                JsonSerializer.Deserialize<Membership[]>(u.Memberships ?? "[]")!), ct);

    public Task<Page<Role>> Roles(int actor, Paging page, int? id, CancellationToken ct) =>
        Search<RoleRow, Role>("Role", actor, page, id, r =>
            new Role(r.RoleId, r.Name, r.RowVer, JsonSerializer.Deserialize<Grant[]>(r.Grants ?? "[]")!), ct);

    public Task<Page<Permission>> Permissions(int actor, Paging page, CancellationToken ct) =>
        Search<Permission, Permission>("Permission", actor, page, null, p => p, ct);

    public Task<int> Create(int actor, NewAccount account, string hash, CancellationToken ct) =>
        db.QuerySingleAsync<int>(Command("auth.usp_User_Create",
            new { ActorUserId = actor, account.Email, account.EmployeeId, PasswordHash = hash }, ct));

    public Task Update(int actor, int id, AccountEdit edit, CancellationToken ct) =>
        Execute("User_Update", new { ActorUserId = actor, id, edit.EmployeeId, edit.IsActive, edit.RowVer }, ct);

    public Task RevokeSessions(int actor, int id, CancellationToken ct) =>
        Execute("User_RevokeSessions", new { ActorUserId = actor, id }, ct);

    public Task<int> CreateRole(int actor, string name, CancellationToken ct) =>
        db.QuerySingleAsync<int>(Command("auth.usp_Role_Create", new { ActorUserId = actor, name }, ct));

    public Task SetRoles(int actor, int id, RoleAssignment edit, CancellationToken ct) =>
        Execute("User_SetRoles", new { ActorUserId = actor, id, edit.RowVer, Roles = JsonSerializer.Serialize(edit.RoleIds) }, ct);

    public Task SetPermissions(int actor, int id, PermissionAssignment edit, CancellationToken ct) =>
        Execute("Role_SetPermissions", new { ActorUserId = actor, id, edit.RowVer, Grants = JsonSerializer.Serialize(edit.Grants) }, ct);
}
