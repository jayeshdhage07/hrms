using Microsoft.AspNetCore.Mvc;

namespace Hrms.Api.Controllers;

[ApiController]
[Route("api/v1/system")]
public sealed class SystemController : ControllerBase
{
    // Deliberately inherits the global fallback policy.
    [HttpGet("version")]
    [ProducesResponseType<VersionResponse>(StatusCodes.Status200OK)]
    [ProducesResponseType<ProblemDetails>(StatusCodes.Status401Unauthorized)]
    public VersionResponse GetVersion() => new("v1");
}

public sealed record VersionResponse(string ApiVersion);
