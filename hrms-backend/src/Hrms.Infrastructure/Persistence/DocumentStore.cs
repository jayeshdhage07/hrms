using Dapper;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Documents;

namespace Hrms.Infrastructure.Persistence;

public sealed partial class SqlStore : IDocuments
{
    public Task<Page<Document>> ListDocuments(int actor, int employeeId, PageOptions page, CancellationToken ct) =>
        ReadPage<Document>("hr.usp_EmployeeDocument_Page", actor, page, new { employeeId }, ct);

    public Task Prepare(int actor, int employeeId, bool isIdentity, CancellationToken ct) =>
        db.ExecuteAsync(Command("hr.usp_EmployeeDocument_Prepare", new { ActorUserId = actor, employeeId, isIdentity }, ct));

    public Task<Saved> Register(int actor, StoredFile file, Upload data, CancellationToken ct) =>
        Change("hr.usp_EmployeeDocument_Register", new { ActorUserId = actor, file.EmployeeId, data.DocumentType,
            data.IsIdentity, data.ReleasedToEmployee, file.StorageKey, file.KeyVersion, file.FileExtension, file.SizeBytes }, ct);

    public async Task<StoredFile> Content(int actor, int documentId, CancellationToken ct) =>
        await db.QuerySingleOrDefaultAsync<StoredFile>(Command("hr.usp_EmployeeDocument_Content",
            new { ActorUserId = actor, EmployeeDocumentId = documentId }, ct)) ?? throw new RequestFailure(404);

    public Task Retire(int actor, int documentId, byte[] rowVer, CancellationToken ct) =>
        db.ExecuteAsync(Command("hr.usp_EmployeeDocument_Retire",
            new { ActorUserId = actor, EmployeeDocumentId = documentId, rowVer }, ct));
}
