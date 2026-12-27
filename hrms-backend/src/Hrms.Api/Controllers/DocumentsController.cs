using Hrms.Api.Security;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Documents;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using static Hrms.Domain.WorkforcePermissions;

namespace Hrms.Api.Controllers;

[ApiController, Route("api/v1")]
public sealed class DocumentsController(DocumentService service, CurrentUser current) : ControllerBase
{
    [HttpGet("employees/{id:int:min(1)}/documents"), Authorize(Policy = DocumentRead)]
    public Task<Page<Document>> Search(int id, [FromQuery] Listing query, CancellationToken ct) =>
        service.List(current.Id, id, query, ct);

    [HttpPost("employees/{id:int:min(1)}/documents"), Authorize(Policy = DocumentManage), EnableRateLimiting("upload")]
    [Consumes("multipart/form-data")]
    [RequestSizeLimit(DocumentService.Limit + 65536)]
    [RequestFormLimits(MultipartBodyLengthLimit = DocumentService.Limit, MemoryBufferThreshold = DocumentService.Limit)]
    public async Task<IActionResult> Add(int id, [FromForm] Upload data, IFormFile file, CancellationToken ct)
    {
        if (Request.Form.Files.Count != 1) throw new RequestFailure(400);
        var extension = Path.GetExtension(file.FileName).TrimStart('.').ToLowerInvariant();
        await using var input = file.OpenReadStream();
        var saved = await service.UploadFile(current.Id, id, data, extension, file.ContentType, input, file.Length, ct);
        return CreatedAtAction(nameof(ContentFile), new { id = saved.Id }, saved);
    }

    [HttpGet("documents/{id:int:min(1)}/content"), Authorize(Policy = DocumentRead)]
    public async Task<IActionResult> ContentFile(int id, CancellationToken ct)
    {
        var file = await service.Download(current.Id, id, ct);
        Response.Headers.XContentTypeOptions = "nosniff";
        return File(file.Data, file.MediaType, $"document-{id}.{file.Extension}");
    }

    [HttpDelete("documents/{id:int:min(1)}"), Authorize(Policy = DocumentManage)]
    public async Task<IActionResult> Delete(int id, [FromBody] RecordVersion data, CancellationToken ct)
    {
        await service.Retire(current.Id, id, data.RowVer, ct);
        return NoContent();
    }
}
