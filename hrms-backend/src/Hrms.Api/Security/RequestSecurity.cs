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
            if (http.GetEndpoint()?.Metadata.GetMetadata<CookieOriginAttribute>() is not null)
            {
                var origin = http.Request.Headers.Origin;
                if (origin.Count != 1 || string.IsNullOrEmpty(origin[0]) ||
                    !string.Equals(origin[0], config["Auth:Origin"], StringComparison.Ordinal))
                    throw new RequestFailure(403);
            }
            await next(http);
        }
        catch (Hrms.Application.Features.Payroll.PayrollIssue ex) when (!http.Response.HasStarted)
        {
            await Results.Problem(statusCode: 409, detail: ex.Message).ExecuteAsync(http);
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
            // Never expose arbitrary SQL messages or row values.
            if (ex.Number == 50409 && Conflict(ex.Message) is { } detail)
                await Results.Problem(statusCode: 409, detail: detail).ExecuteAsync(http);
        }
    }

    private static string? Conflict(string message) => message switch
    {
        "Export limit exceeded." => "The export is too large. Select a shorter period or a smaller population.",
        "Requested session is taken." => "The selected time overlaps pending or approved leave.",
        "Insufficient balance." => "This exceeds the negative balance limit, including pending leave.",
        "Month is locked." or "Schedule affects a closed period." or "Policy affects a closed period." =>
            "An affected month is locked. Review month locks with HR.",
        "Cannot unlock after payroll use or stale change." => "Refresh the lock list. Payroll-claimed months cannot be reopened.",
        "Complete month required." => "Choose a completed calendar month.",
        "Resolve attendance exceptions first." => "Check for missing shifts, weekly offs, missing punches or conflicting attendance.",
        "Resolve pending approvals first." => "Resolve leave and regularisation requests before closing this month.",
        "Active ranges overlap." => "End the existing assignment or calendar before adding an overlapping range.",
        "Policy collision or inactive master." => "Check for inactive locations, inactive leave types or overlapping policies.",
        "Policy, eligibility, date or half day conflict." => "Check eligibility, half-day permission and policy coverage for the whole request.",
        "Duration outside policy." => "Choose working dates within the permitted duration.",
        "Missing schedule or location changed. Split at the transfer." => "Check shifts and split the request at any location transfer.",
        "Punch order or correction conflict." => "Check your latest punch or approved correction.",
        "No shift assigned." => "Ask HR to assign a shift for this workday.",
        "Invalid workday or duplicate request." => "Check your times and any pending correction on this workday.",
        "Request changed." => "This request has already changed. Refresh the list.",
        "Payroll input changed." => "Inputs have changed. Withdraw any approval and recalculate.",
        "Lock required before payroll." => "Ask HR to resolve attendance and lock the wage month.",
        "Payroll state changed." => "Reload the payroll run and check its state.",
        "Missing or competing payroll policy." => "Check the effective dates of the payroll policy.",
        "Process payroll in month order." => "Lock earlier payroll before calculating later months.",
        "Incomplete payroll export." => "Export blocked. Check the full locked population and your access.",
        "Deposit must equal locked TDS." => "Check the payment date and allocate the full locked TDS amount.",
        "Unverified payroll policy." => "An approved statutory policy is required for this operation.",
        "Invalid or stale privacy decision." => "Refresh the privacy queue and check the current stage before deciding.",
        "Missing policy." => "Select a retention review date and record group, or confirm the consent purpose.",
        "Recovery setup failed." => "Sign in again to restart authenticator setup.",
        "Employee has financial or exit history." => "Keep this record for payroll history. Use the exit workflow instead.",
        "Exit changed." or "Clearance changed." => "Refresh the exit before continuing.",
        "Check settlement inputs." => "Confirm the dated earned leave policy, divisor and locked final salary.",
        "Check gratuity rule." => "Check the effective gratuity rule and verification status.",
        "Settlement inputs changed." => "Refresh the settlement. Withdraw and recalculate if an input changed.",
        "Wait for exit and complete clearance." => "Complete all clearance items and wait until after the last working day.",
        "Check resignation dates and open requests." or "Check notice period and recovery authority." or
        "Resolve later leave, assignments or locked periods first." or "Transfer administrator responsibilities before exit." or
        "Reassign direct reports before accepting." or "Select eligible clearance owners." or
        "Complete clearance and publish settlement before closing." or "Finalize regular payroll first." or
        "Invalid settlement transition." or "Invalid exit transition." or "Choose a paid earned leave type." => message,
        _ => null
    };
}
