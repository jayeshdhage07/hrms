# HRMS

Phase 2 provides an Angular workspace and a six-project .NET solution for one company with multiple locations. The dashboard checks API availability. No database, employee data, Azure account or sign-in is needed for the scaffold.

## Prerequisites

- Node.js 24 LTS, version 24.15.0 or newer in that line, and npm. The lockfile was generated with npm 12.2.3. npm scripts use the workspace Angular CLI 22.
- .NET 10 SDK. For IDE development, use Visual Studio 2026 with ASP.NET and web development support.
- A development machine where application control permits locally built .NET executables and test assemblies. See [verification notes](docs/PROGRESS.md).

Commands below use PowerShell from the repository root. Use separate terminals for the API and Angular.

## 1. Start the API

```powershell
dotnet restore .\hrms-backend\Hrms.sln
dotnet run --project .\hrms-backend\src\Hrms.Api --launch-profile http
```

In Visual Studio 2026, open [Hrms.sln](hrms-backend/Hrms.sln), set **Hrms.Api** as the startup project and select the **http** launch profile to match the proxy. The optional **https** profile also listens on port 7148. Development uses local loopback HTTP for the health probe. The production pipeline enables HSTS and HTTPS redirection.

| Development URL | Expected result |
|---|---|
| [Health](http://localhost:5076/api/v1/health) | Anonymous liveness check returning `Healthy`. No SQL connectivity check. |
| [OpenAPI](http://localhost:5076/openapi/v1.json) | Built-in JSON document, exposed only in development. |
| [Version](http://localhost:5076/api/v1/system/version) | HTTP 401 with ProblemDetails for an unauthenticated client. |

[Hrms.Api.http](hrms-backend/src/Hrms.Api/Hrms.Api.http) contains the same probes. The global fallback requires authentication. Issuing tokens and business permission policies are scheduled for a later phase. The test authentication handler lives only in the integration test project.

## 2. Start the web app

```powershell
Set-Location .\hrms-front-end
npm.cmd ci
npm.cmd start
```

Open [the dashboard](http://localhost:4200/dashboard). The lazy dashboard distinguishes a healthy API, an empty response and an unavailable service. Use **Refresh** to check again. If the API is down, the shell can still start.

[proxy.conf.json](hrms-front-end/proxy.conf.json) forwards `/api/**` to `http://localhost:5076` in development. Restart the Angular server after changing the proxy. Both [environment files](hrms-front-end/src/environments) use the relative base `/api/v1`. Production hosting must route that path to the API. Browser configuration is public and must contain no secrets.

## Build and test

From the repository root after installing dependencies, run the following commands. Stop running servers first to avoid locked build outputs.

```powershell
dotnet build .\hrms-backend\Hrms.sln --configuration Release
dotnet test .\hrms-backend\Hrms.sln --configuration Release --no-build

Set-Location .\hrms-front-end
npm.cmd run build
npm.cmd test -- --watch=false
```

The .NET unit tests check project dependencies from the source checkout. Integration tests use an in-process host for liveness, development OpenAPI, fallback authorization, 401 and 403 responses. Angular uses Vitest and a mock HTTP backend to test navigation and connection states. No test requires SQL or Azure.

If Windows reports `0x800711C7`, Windows Application Control has blocked a local binary. Ask the device administrator for an approved development environment or signing process. A test discovery failure leaves the tests unverified.

## Structure and configuration

- [Angular](hrms-front-end/src/app) uses strict TypeScript, zoneless OnPush components, Material, an eagerly loaded CoreModule, a SharedModule and a lazy DashboardModule. Component, directive and pipe schematics default to NgModules.
- [Backend](hrms-backend/src) keeps Domain independent. Application references Domain, Infrastructure references Application, and Api composes Application and Infrastructure. Nullable analysis and warnings as errors apply to all six projects.
- Structured logs go to the configured ASP.NET Core providers. Azure Monitor OpenTelemetry is opt-in through `APPLICATIONINSIGHTS_CONNECTION_STRING`. Keep local secrets in .NET user-secrets and use Key Vault with managed identity in Azure. No connection string is committed.
- See [architecture and open decisions](docs/PLAN.md), [database conventions](docs/DATABASE.md) and [phase status](docs/PROGRESS.md). SQL scripts are separate from scaffold startup and tests.
