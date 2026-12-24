# HRMS

This HRMS serves one company with multiple locations. The Angular workspace uses a controller-based .NET API and SQL Server. The dashboard and management screens require sign-in.

## Prerequisites

- Node.js 24 LTS, version 24.15.0 or newer in that line, and npm. The lockfile was generated with npm 12.2.3. npm scripts use the workspace Angular CLI 22.
- .NET 10 SDK. For IDE development, use Visual Studio 2026 with ASP.NET and web development support.
- SQL Server 2025 Developer or Express. For an existing Evaluation instance, follow the [local edition upgrade guide](docs/DATABASE.md#switch-an-existing-sql-server-2025-evaluation-instance-to-enterprise-developer).
- A development machine where application control permits locally built .NET executables and test assemblies. See [verification notes](docs/PROGRESS.md).

Commands below use PowerShell from the repository root. Use separate terminals for the API and Angular.

## 1. Initialize the first administrator once

Apply [migrations 001–044](docs/DATABASE.md) to the intended development database before starting this API. Run the bootstrap helper only on first setup.

```powershell
.\hrms-backend\database\Run-Database.ps1 -Server localhost -Database HRMS_Dev
```

The local default is `HRMS_Dev` on `localhost` with Windows authentication over shared memory.
For a different development database, configure the API's `ConnectionStrings:Hrms` user-secret first.
Confirm the intended database before continuing. Use a deployment identity for this step.

```powershell
Set-Location D:\projects\hrms
.\hrms-backend\Initialize-Administrator.ps1
```

Enter the first administrator's email and a unique 15–128 character password, then confirm it.
The helper uses the API project's `Bootstrap:Email` and `Bootstrap:Password` user-secrets,
runs `dotnet run --project .\hrms-backend\src\Hrms.Api --launch-profile http -- bootstrap`
and removes both temporary keys in a finally block. These two names are reserved for setup.
The CLI reads them only from user-secrets. The operation refuses to run after initialization.
It never starts a web listener. If interrupted, remove both keys with
`dotnet user-secrets remove Bootstrap:Password --project .\hrms-backend\src\Hrms.Api`
and the same command for `Bootstrap:Email`. Keep credentials out of source control, screenshots and logs.

## 2. Start the API

Before the first authenticator enrollment on a fresh development installation, initialize the data key once with `.\hrms-backend\Initialize-DataKey.ps1`. For an existing database, preserve the original key and its version. Never replace a key to troubleshoot sign-in.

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

[Hrms.Api.http](hrms-backend/src/Hrms.Api/Hrms.Api.http) contains the same probes. The global fallback requires authentication. Development creates a new in-memory signing key on startup unless a base64 `Auth:SigningKey` of at least 32 random bytes is configured. Outside development this key is required. Configure the exact HTTPS web origin as `Auth:Origin` without a trailing slash. Store production secrets in Key Vault. Use a runtime identity restricted to `app_executor`.

## 3. Start the web app

```powershell
Set-Location .\hrms-front-end
npm.cmd start
```

Run `npm.cmd ci` first on a fresh checkout. Open [Sign in](https://localhost:4200/auth/login) and use the credentials from step 1. Angular serves HTTPS for secure cookies. If your browser does not trust the generated development certificate, use a trusted localhost certificate with `npm.cmd start -- --ssl-cert <certificate.pem> --ssl-key <private-key.pem>`. Keep keys outside the repository. The development origin must match `https://localhost:4200` exactly.

Use **Users** to create accounts, link employees, change activation, assign roles and revoke sessions. **Roles & permissions** edits individual Own, Team and All grants. Administrative operations require All. Your own account and roles assigned to you are protected against access changes. New users have no grants until a role is assigned. Changing an account or its role membership signs the affected user out.

[proxy.conf.json](hrms-front-end/proxy.conf.json) forwards `/api/**` to `http://localhost:5076` in development. Restart the Angular server after changing the proxy. Both [environment files](hrms-front-end/src/environments) use the relative base `/api/v1`. Production hosting must route that path to the API. Browser configuration is public and must contain no secrets.

### Optional Auth0 profile

Open [Sign in](https://localhost:4200/auth/login) and select **Continue with Auth0** or **Sign up with Auth0**. The official Angular SDK opens Universal Login. A successful return shows the Auth0 name and email on the login page, with **Sign out of Auth0**. Signup availability depends on the tenant connection. Auth0 and HRMS have separate sessions. For employee records, sign in with your HRMS credentials and authenticator. Auth0 signup does not create an employee, assign roles or issue an HRMS session.

Development uses the SPA on `jayeshdhage.us.auth0.com`. Keep Allowed Callback URLs, Allowed Logout URLs and Allowed Web Origins set to `https://localhost:4200`. Use `npm.cmd start -- --port 4200` and verify the HTTPS origin in the terminal. Decline any prompt to switch ports. The Angular CLI dev server does not accept Vite’s `--strictPort` flag. Set the origin explicitly in the Auth0 dashboard before testing another host.

If Auth0 reports no enabled connections, open **Applications → Applications → your SPA → Connections** in the [Auth0 dashboard](https://manage.auth0.com/). Enable the approved identity source for this client. For email and password this is often the database connection `Username-Password-Authentication`. Only allow new registrations if your organization permits them. This setting is separate from HRMS passwords and Google Authenticator enrollment.

The SDK is scoped to the lazy authentication NgModule and uses an in-memory token cache. The root callback stays intact until the SDK validates the response and navigates to `/auth/login`. Ordinary root visits still use the guarded dashboard. The HRMS interceptor sends only HRMS credentials to the API. Never add an Auth0 client secret to Angular. Before production, review the SPA registration, tenant region and approved HTTPS origins. If changing tenants, update the environment settings and the exact CSP hosts in `angular.json` and `public/web.config`.

### Sign in after the Phase 9 upgrade

Restart the API and Angular together after upgrading. Existing sessions require sign-in again. Each account needs a separate authenticator entry.

1. Sign in on your computer. On the first sign-in, HRMS creates the QR code locally in your browser.
2. On Android, open **Google Authenticator**, tap **+**, select **Scan a QR code** and scan the code on the computer. Look for the HRMS entry with your email address.
3. Enter its six-digit code in HRMS within five minutes and select **Verify and sign in**. Save the ten single-use recovery codes securely, then select **I saved my codes**.

If you cannot scan, select **Can’t scan? Enter key manually**. Use **Enter a setup key** in Google Authenticator and choose **Time based**. If enrollment expires, sign in again and use the new QR code. Never share a screenshot, key or recovery code. The setup screen gives Android instructions. Standard time-based codes do not identify the device platform.

Already enrolled accounts use their existing code. A password reset leaves the authenticator in place. Arrange a verified recovery process before rollout in case someone loses both their device and codes.

Protected changes require sign-in within the previous 15 minutes. A refresh does not renew that verification. The maximum session lifetime is 14 days. Keep the data encryption keys available for the lifetime of enrolled accounts.

## 4. Organisation and employee workspace

For a new Windows development profile, run the following once from the repository root before storing protected details. The script preserves existing API settings and refuses to overwrite existing PII configuration. Restart the API if already running.

```powershell
.\hrms-backend\Initialize-DataKey.ps1
```

Keep a secure recovery copy of the data key separately from the database. Existing encrypted rows and files need their original keys. Never clear all user-secrets to troubleshoot a mail or login problem. Configure production with Key Vault and managed identity as described in the [feature guide](docs/VERTICAL-SLICE.md).

1. Sign in as SuperAdmin. In **Users**, create a separate HR account and assign the existing **HRAdmin** role. SuperAdmin has organisation read access and employee write access. Sensitive details, organisation edits and document administration require separate permissions.
2. Sign in as the HR account. Create at least one active location, department and designation. Each master can be edited or deactivated. The employee form uses active records.
3. Open **Employees** and add the reporting manager before assigning direct reports. The employee code is entered manually. For self-service, link the user to the employee ID under **Users** and assign Employee or Manager as appropriate.
4. Select an employee for profile, employment history, identity, bank, statutory details and documents. The server enforces access for each operation. Editing an assignment requires an effective date. Closing a bank or statutory period preserves history.
5. Upload only reviewed and redacted PDF, PNG or JPEG files up to 10 MB. Windows Defender, Windows PowerShell 5.1, PDF rendering and an installed Windows OCR language are required. Failed checks block registration. New uploads are decoded and rebuilt from pixels before encryption. PDFs accept up to 50 pages. The stored copy loses selectable text, metadata, forms and digital signatures. Keep signed originals in the approved records system. Private encrypted files are stored under `%LOCALAPPDATA%\HRMS\Development\documents` for the account running the API. Include this folder in protected backups. Files are downloaded only via authenticated API calls.

## Password recovery and security settings

For real delivery, configure a TLS-enabled SMTP account. In Visual Studio, right-click **Hrms.Api** and select **Manage User Secrets**. Add a `Mail` object with `Host`, `Port` (default 587), `From`, `User` and `Password`. Keep this JSON outside Git. Restart the API. The sender uses SMTP STARTTLS and the configured HTTPS origin. Open the link on a machine that can reach that origin. The localhost development link works on the development laptop. Without SMTP, sign-in and authenticated changes still work. Recovery returns the same generic response for known and unknown addresses. Check the API log for a delivery failure. A single API worker retries protected files in `%LOCALAPPDATA%\HRMS\Development\ResetMail` every 15 seconds until delivery or expiry. The directory can be overridden with `Mail:QueueDirectory`. Restrict it to the API account, outside web roots. Use persistent ASP.NET Data Protection keys and storage per environment. A crash after delivery can cause duplicate messages. Request a fresh link if a previous one expired.

Access JWTs last 15 minutes and stay in Angular memory. Reloading a protected route uses the seven-day HttpOnly, Secure, SameSite=Strict cookie. Only hashes of refresh and recovery secrets reach SQL. Each refresh rotates the token. Reuse, logout and administrative session revocation invalidate the corresponding live session. Recovery links expire after 30 minutes and carry the token in the URL fragment. Password changes and resets invalidate all sessions for that user. Five failed logins trigger a 15-minute lockout. Authentication actions are rate limited per source IP and action, with 5 forgot-password, 60 refresh and 15 other attempts per minute. Configure trusted client IP forwarding before hosting behind a shared reverse proxy.

### Deployment checks

See the [Azure deployment and recovery runbook](docs/AZURE.md) for the Central India templates, environment approvals, same-origin routing, provisioning prerequisites and rollback. Cloud jobs are disabled by default. If the Auth0 tenant changes, also update the exact CSP hosts in `hrms-front-end/public/staticwebapp.config.json`.

- Set `AllowedHosts` to the actual API host names. Only add the immediate proxy IP to `TrustedProxies` when it overwrites forwarded headers. Use the production Angular `web.config` on IIS or apply equivalent headers on the web host. Keep the SPA and API on the same HTTPS origin.
- Set `Auth:BlockedHashesFile` outside Development to a trusted offline UTF-8 list of SHA-256 hashes of compromised passwords, one 64-character hexadecimal digest per line. Protect the file against modification and refresh it regularly. Startup rejects missing, empty or malformed lists.
- Complete the [privacy and incident checklist](docs/PRIVACY.md). Only designated staff should receive `Privacy.Manage` with All scope. Restrict use of the deployment identity. Run the API as a separate principal in `app_executor`.

## Build and test

Use a dedicated, migrated `HRMS_Test` for rollback tests. The [payroll and exit demo](docs/DEMO-DATA.md#payroll-and-exits) permanently locks historical attendance in `HRMS_Dev`. The integration fixtures need those periods open. On a new Windows development machine, provision the test database once and rerun the migration command after schema changes.

```powershell
sqlcmd -S lpc:localhost -E -C -d master -b -Q "IF DB_ID('HRMS_Test') IS NULL CREATE DATABASE [HRMS_Test]"
sqlcmd -S lpc:localhost -E -C -d master -b -Q "IF EXISTS(SELECT 1 FROM sys.databases WHERE name='HRMS_Test' AND is_read_committed_snapshot_on=0) ALTER DATABASE HRMS_Test SET READ_COMMITTED_SNAPSHOT ON WITH NO_WAIT"
.\hrms-backend\database\Run-Database.ps1 -Server localhost -Database HRMS_Test
```

From the repository root after installing dependencies, run the following commands. Stop running servers first to avoid locked build outputs.

```powershell
dotnet build .\hrms-backend\Hrms.sln --configuration Release
dotnet test .\hrms-backend\Hrms.sln --configuration Release --no-build

Set-Location .\hrms-front-end
npm.cmd run build
npm.cmd test -- --watch=false
```

The integration suite uses a shared test host configuration with isolated mail, ephemeral protection keys and no scheduled account or mail workers. SQL-backed tests require local `HRMS_Test` with Windows authentication. An optional `HRMS_TEST_SQL` must point to this database on the local default instance. Use synthetic data only. Each test uses synthetic accounts in a rollback transaction. Test execution can advance identities and rowversions. A fresh database exercises bootstrap creation. An initialized database uses a temporary administrator within the test transaction. Angular uses Vitest and a mock HTTP backend. No Azure or live email account is required.

If Windows reports `0x800711C7`, Windows Application Control has blocked a local binary. Ask the device administrator for an approved development environment or signing process. A test discovery failure leaves the tests unverified.

## Structure and configuration

- [Angular](hrms-front-end/src/app) uses strict TypeScript, zoneless OnPush components, Material, an eagerly loaded CoreModule, a SharedModule and a lazy DashboardModule. Component, directive and pipe schematics default to NgModules.
- [Backend](hrms-backend/src) keeps Domain independent. Application references Domain, Infrastructure references Application, and Api composes Application and Infrastructure. Nullable analysis and warnings as errors apply to all six projects.
- Structured logs go to the configured ASP.NET Core providers. Azure Monitor OpenTelemetry is opt-in through `APPLICATIONINSIGHTS_CONNECTION_STRING`. Keep local secrets in .NET user-secrets and use Key Vault with managed identity in Azure. No connection string is committed.
- See [architecture and open decisions](docs/PLAN.md), [database conventions](docs/DATABASE.md), [vertical slice guide](docs/VERTICAL-SLICE.md) and [phase status](docs/PROGRESS.md). Deploy SQL scripts separately from API startup and tests.
