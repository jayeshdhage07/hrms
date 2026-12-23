using Hrms.Application;
using Microsoft.Data.SqlClient;

namespace Hrms.Api.Security;

[AttributeUsage(AttributeTargets.Method)]
public sealed class CookieOriginAttribute : Attribute;

public sealed class RequestSecurity(RequestDelegate next, ILogger<RequestSecurity> logger, IConfiguration config)
{
    public async Task InvokeAsync(HttpContext http)
    {
        try
        {
            http.Response.Headers.CacheControl = "no-store";
            if (http.GetEndpoint()?.Metadata.GetMetadata<CookieOriginAttribute>() is not null)
            {
                var origin = http.Request.Headers.Origin;
                if (origin.Count != 1 || string.IsNullOrEmpty(origin[0]) ||
                    !string.Equals(origin[0], config["Auth:Origin"], StringComparison.Ordinal))
                    throw new RequestFailure(403);
            }
            await next(http);
        }
        catch (RequestFailure ex) when (!http.Response.HasStarted)
        {
            http.Response.StatusCode = ex.Status;
        }
        catch (SqlException ex) when (!http.Response.HasStarted)
        {
            // SQL exception text may contain a duplicate key (email). Never log it.
            http.Response.StatusCode = ex.Number switch
            {
                50401 => 401, 50403 => 403, 50404 => 404,
                50409 or 2601 or 2627 or 1205 or 547 => 409, _ => 500
            };
            if (http.Response.StatusCode == 500)
                logger.LogError("Database failure {Number} for trace {TraceId}", ex.Number, http.TraceIdentifier);
        }
    }
}
