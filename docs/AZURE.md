# HRMS Azure deployment and recovery

**Phases 10A–10C cover local preparation.** No infrastructure, cloud identity, GitHub environment, runner or deployment is created by checking out this repository. Obtain separate approval before provisioning dev, performing a restore drill or deploying production. Treat an Azure preview as a cloud operation.

## 10A · Topology and operating limits

```mermaid
flowchart LR
    User[Browser] -->|HTTPS| SPA[Standard Static Web Apps]
    SPA -->|linked /api| API[Linux App Service .NET 10]
    API -->|managed identity| SQL[Azure SQL]
    API -->|managed identity| KV[Key Vault]
    API -->|managed identity| Blob[Private Blob containers]
    API -->|raw upload| Scan[Quarantine and Defender]
    API -->|OpenTelemetry| Monitor[Application Insights]
    API -->|recovery mail| ACS[Communication Services Email]
    Actions[GitHub Actions] -->|OIDC| ARM[Deployment and migration identities]
```

[Resource group template](../infra/main.bicep) and [dev](../infra/main.dev.bicepparam) / [prod](../infra/main.prod.bicepparam) parameters target existing dedicated groups `rg-hrms-dev-cin` and `rg-hrms-prod-cin`. All regional compute, storage, SQL, vault and monitoring resources use Central India. Static Web Apps distributes public files globally with its resource in East Asia. Communication Services uses the India data location. Review cross-border processing, the optional US Auth0 tenant and any external mail recipients under the [privacy checklist](PRIVACY.md) before production.

| Setting | Dev | Production |
|---|---|---|
| App Service | Linux B1, one instance | Linux P0v3, one instance and staging slot |
| Azure SQL | Basic, local backups, 7 days | S1, zone backup request, 35 days |
| Document and protection blob history | 7 days | 30 days |
| Quarantine scan cap per month | 5 GB | 20 GB |
| Monthly budget alerts | 4,000 | 13,000 |

Budgets use subscription currency. Confirm INR billing and review prices before applying. Alerts at 80% and 100% do not cap spending. Include runner hosting, logs, scans, email, backup growth, network charges and taxes. Confirm SKU availability, backup redundancy, quota, service registration, Defender availability and budget support in the intended subscription. A single instance and local redundant document storage leave availability and regional disaster recovery risks. Agree recovery objectives before launch.

The API integrates with a delegated subnet using service endpoints. Storage and Key Vault default to deny with trusted Azure services exceptions. The runner IP is allowed for the persistent account, vault and SQL. SQL accepts the subnet and one runner IP, with Entra-only authentication. These are filtered public endpoints. Production staging permits only the runner address. Check the Linux slot warm-up path and SCM access from the deployment network before release.

The browser calls relative `/api/v1` on the exact SWA origin through the [linked backend](https://learn.microsoft.com/azure/static-web-apps/apis-app-service). Keep the linked identity provider on App Service, HTTPS-only at ingress, the refresh cookie Secure, HttpOnly, SameSite=Strict and scoped to `/api/v1/auth`, and the exact origin check. Do not point Angular to the separate App Service hostname. A custom hostname requires an explicit origin and allowed-host change. Register the chosen origin with the Auth0 SPA for callbacks, logout and web origins if the optional profile is enabled. Auth0 has no HRMS role grants.

## 10B · Runtime prerequisites after infrastructure approval

1. From an authorized network, use a temporary operator identity with narrowly scoped data permissions. In Key Vault, create independent `hrms-signing` and `hrms-pii` secrets, each containing base64 of 32 cryptographically random bytes. Set `hrms-tan` to the approved employer TAN before statutory exports. Keep all secret values out of command arguments, logs and GitHub. Never reuse production values in dev. Bicep creates the RSA wrapping key `hrms-protection`.
2. Upload the reviewed UTF-8 password blocklist as `configuration/blocked-sha256.txt` in the persistent account via Entra authentication. Use one SHA-256 digest per line with 64 hexadecimal characters. Verify the provenance and integrity. The application loads the corpus at startup. Missing, empty or malformed files block startup. After key and role propagation, refresh App Service Key Vault references and restart both slots. Repeat on corpus updates.
3. Both system identities receive scoped blob, vault, telemetry and email roles. Each SQL identity uses only `app_executor`. The API and staging share the same database, application discriminator and wrapped Data Protection ring in `protection/keys.xml`. Staging suppresses scheduled separation and recovery mail jobs. Never run business tests against the production slot database.
4. Defender scans randomly named originals in the separate incoming account. Require index tag results, verify a clean-file scan and test failure handling in approved dev. Unknown, ambiguous, absent or timed-out verdicts fail closed. Cleanup deletes the original, with a lifecycle policy for abandoned uploads. Never enable raw quarantine backup or public access. Confirm Defender can scan through storage network controls. Exhausting the scan cap blocks uploads. Monitor latency against the [45-second API limit](https://learn.microsoft.com/azure/static-web-apps/apis-overview). Large files can time out.
5. The Linux artifact includes Poppler, Netpbm and Tesseract English with distro libraries and notices. The worker runs in a private temporary directory with a clean environment, CPU, file, memory and time limits. It rebuilds images and PDFs and checks for unredacted identifiers. This process shares the App Service host. OCR may miss text, including regional scripts. Retain manual redaction review. Patch the worker through regular rebuilds and review licensing before redistributing artifacts.
6. Test an actual reset to an authorized test inbox. Confirm India sender availability, verified sender domain, sending rights and quotas. The app uses managed identity with Communication Services. An encrypted recovery queue lives under `/home/data/hrms/reset-mail` with one active worker and 30-minute expiry. Verify persistent storage and worker behavior on swap. Establish a coordinated durable queue before scaling out. Review Application Insights ingestion, IP masking, proxy rate limits and redaction using synthetic data. Never log recovery URLs, auth headers, request bodies or SQL parameter values.

## 10C · GitHub setup and release

Keep `HRMS_AZURE_ENABLED` unset until cloud activity is approved. Each workflow requires protected `master`. Restrict workflow changes and self-hosted runners to trusted branches with owner review. Use ephemeral runners with clean caches, no interactive users, debug tracing off and no untrusted pull request access.

1. Configure GitHub environments `dev` and `prod` with branch restrictions. For prod require a separate reviewer, disallow self-approval and administrator bypass. Confirm plan support. The [login action](../.github/actions/azure/action.yml) also verifies an approved prod review by another user through the [workflow approvals API](https://docs.github.com/rest/actions/workflow-runs#get-the-review-history-for-a-workflow-run). Missing evidence blocks login. Keep environment permission and workflow review as the primary controls.
2. Configure three separate Entra federated clients per environment. Use issuer `https://token.actions.githubusercontent.com`, audience `api://AzureADTokenExchange`, and subject `repo:OWNER/REPO:environment:dev` or `repo:OWNER/REPO:environment:prod`. Restrict the trust to this repository. Store only IDs and configuration as variables. All workflows targeting an environment share the same subject, so protect changes to all workflows and use time-bound infrastructure permissions.
3. Set repository variable `HRMS_AZURE_ENABLED=true` only for approved work. Set environment variables from the table. The separate environment variable `HRMS_INFRA_APPLY=true` permits an explicit apply. Clear it immediately after provisioning.

| Environment variable | Required setting |
|---|---|
| `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` | Expected tenant and subscription GUIDs |
| `AZURE_INFRA_CLIENT_ID` | Dedicated deployment identity scoped to the group, including template deployments, role definitions/assignments, budget and Defender configuration. Pre-register providers with a separate administrator. |
| `AZURE_SQL_CLIENT_ID` | Read deployment outputs, connect as contained Entra migration user with schema, grant and user management rights in the target database only |
| `AZURE_RELEASE_CLIENT_ID` | Read deployment outputs, deploy App Service ZIP, swap slots, read the specific SWA publishing token |
| `SQL_ADMIN_GROUP`, `SQL_ADMIN_OBJECT_ID` | Entra DBA group name and group object GUID |
| `DEPLOYMENT_EGRESS_IP` | Dedicated fixed public IPv4 of the isolated deployment runner, without CIDR |
| `BUDGET_CONTACT`, `BUDGET_START` | Approved cost mailbox and first day of budget start month at midnight UTC in ISO 8601 |

The Windows x64 runner labelled `hrms-test` needs the [local test prerequisites](../README.md#build-and-test), SQL Server with disposable `HRMS_Test` using read committed snapshot, PowerShell 7, Windows PowerShell, Defender and OCR. It must have permission to execute project assemblies. Never grant this runner cloud access. The Linux x64 runners labelled `hrms-dev` and `hrms-prod` need Docker, Bash, Azure CLI, Bicep, GitHub CLI, jq, curl, unzip and PowerShell 7 with System.Data.SqlClient. Use a separate pool for each environment. The hosted Ubuntu packaging job installs its image utilities only when run.

### Validate the Linux inspector without Azure

On an isolated Ubuntu 24.04 x86-64 build runner with the packages listed in the
[release workflow](../.github/workflows/release.yml), run the following from the repository root.

```bash
out=$(mktemp -d)
bash infra/scripts/pack-inspector.sh "$out/inspector"
```

The script tests the bundled loader and native tools in a fresh directory per upload with the API's
minimal environment. Expect nine PASS lines. Valid PNG, JPG, JPEG and two-page PDF cases must
produce readable pixels. Their four malformed counterparts and a 51-page PDF must exit with 22.
A missing tool, unexpected exit, timeout or wrong page count fails the package job. These checks
exercise local sanitization. Defender scanning and managed storage need separate approved dev checks.

### Release order

1. Run [HRMS release](../.github/workflows/release.yml) with `validate`. Require the .NET tests, replay check, Angular tests, audit, Linux publish, native worker fixture tests and ZIP hashes. External actions are pinned to full commit SHAs. For an update, verify the release against the upstream repository, resolve annotated tags to their commit, and review the diff before updating the SHA and version comment together.
2. After separate approval, use [Azure infrastructure](../.github/workflows/infrastructure.yml) with `preview`. Inspect changes, names, destination, costs and role assignments. Only then enable apply for that environment and explicitly select `apply`. Keep the named deployment `hrms-dev` or `hrms-prod` because subsequent jobs read its outputs. Verify the apply step ran. A disabled gate can skip a step or job.
3. Complete the runtime prerequisites. A DBA must provision the SQL migration client as a contained external user using its service principal **object ID**, with rights limited to the target database. The migration client needs permission to create schemas, objects, roles, users, execute migrations and grant procedure access. Use temporary elevated database permissions during approved releases only. Use a separate operator for bootstrap.
4. Select `dev` to release to dev. The [deployment workflow](../.github/workflows/deploy.yml) validates SHA-256 checksums, runs the journalled SQL runner and a second dry run, then maps system identity object IDs to `hrms_web` and, in prod, `hrms_stage`. Unexpected identities or privileges stop execution. Review [runtime grants](../infra/sql/Grant-Runtime.sql) if an app is recreated. Never edit a journalled script or copy demo fixtures to Azure.
5. The workflow deploys the API ZIP through Azure CLI. The Static Web Apps action receives a masked, site-specific [deployment token](https://learn.microsoft.com/azure/static-web-apps/build-configuration) fetched at runtime through OIDC. This token remains a reusable credential at Azure. No deployment password or token is stored in GitHub. Limit list access and rotate after exposure.
6. On an empty database grant a named operator temporary EXECUTE on `dbo.usp_Administrator_Bootstrap`. From an approved administrator workstation on the allowed network, verify the Azure CLI tenant and identity. Use the local API project’s **Manage User Secrets** for `Bootstrap:AzureServer` (exact SQL hostname), `Bootstrap:AzureDatabase`, `Bootstrap:Email`, a unique initial `Bootstrap:Password` and `Auth:BlockedHashesFile` pointing to a local copy of the reviewed corpus. Use Development locally and run `dotnet run --project hrms-backend/src/Hrms.Api -- bootstrap-azure`. This operator process uses an Entra CLI token, hashes the password and calls the existing one-time procedure. Remove bootstrap secrets, revoke the grant immediately and enroll MFA. No bootstrap HTTP endpoint exists.
7. Check browser login, refresh rotation, logout, MFA, reset, document round-trip, payroll export permissions, audit and masked telemetry with authorized synthetic data. Verify the direct production API host rejects public traffic. Inspect cookie attributes and the exact forwarded Origin through SWA. Confirm signing and data protection survive a restart. Recheck proxy rate limiting under expected load. Accept no trust-all forwarded headers.
8. After a successful restore drill and explicit prod authorization, prepare prod separately and run `promote`. It builds once, tests and deploys to dev, then waits for production environment review before promoting those same ZIPs. Verify the dev result and commit before approving. Staging must pass readiness, health, 401 and origin rejection before swap. Public smoke also checks the SPA deep link, release SHA, 401 for a missing cookie with the correct origin and denial of direct API access.

## Backup, restore drill and rollback

- Before any change, record the UTC checkpoint, deployment run ID, ZIP checksums, SQL journal head, last restorable time, vault key versions and document version inventory in the protected change record. Keep a verified release artifact beyond GitHub’s 30-day window if required. Monitor backup failures and key expiry. Soft deletion and version history alone do not provide an independent regional backup.
- Use Azure SQL point-in-time restore into a **new isolated database** after approval. Keep email, scheduled expiry and normal users disconnected. Restrict access to the recovery team. Restore matching document versions and the protection ring into isolated storage. Retain the original PII secret versions, RSA wrapping key versions and application discriminator. Key Vault has 90-day soft delete and purge protection. Maintain protected vault backups and test recovery under Azure subscription and geography constraints.
- Compare journal hashes, row counts, locked payroll totals, maker-checker history, leave balances, scope permissions and audit continuity. Verify decryption of authorized sample documents without logging contents. Check orphaned files, data subject deletions and any post-checkpoint changes. Record actual data loss and elapsed recovery time. Reconcile payroll externally before reopening. Require owner sign-off before cutover or cleanup.
- If deployment fails before swap, leave live traffic on the current slot. For a failure after a successful swap the workflow attempts to swap back the API. Verify the outcome manually, especially on first deployment or cancellation. SWA and SQL do not roll back with a slot. For a frontend regression, use the last approved run’s verified `web.zip` through the same protected SWA publication step. Dev has no spare slot, so redeploy the last known good `api.zip` as well. Recheck the matching release and smoke endpoints.
- Require additive migrations compatible with both slot versions. Correct bad migrations with a reviewed forward script. For corruption, pause writes, restore and reconcile in isolation, then authorize cutover. Revoke restored sessions, rotate signing material if required and ensure old reset tokens and queued email cannot be replayed. Never overwrite a live database with an unverified restore. Repeat the release smoke and access checks before reopening.
