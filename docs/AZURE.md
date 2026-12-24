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

### Isolate identities, environments and runners

Create four separate GitHub environments per stage with the names below. Each environment needs its own federated Entra application, service principal, least-privilege assignment and isolated ephemeral Linux x64 runner pool. The runner label is `hrms-` followed by its exact environment name. Restrict pools to the approved repository and workflows. Retire any earlier shared `dev` or `prod` trust after migration. Never give a single application multiple purposes or broad federated subjects.

| GitHub environments | Client ID variable | Scope |
|---|---|---|
| `dev-preview`, `prod-preview` | `AZURE_PREVIEW_CLIENT_ID` | Resource reads and the what-if/validation actions required for ProviderNoRbac. No resource changes or role assignments. |
| `dev-infra`, `prod-infra` | `AZURE_INFRA_CLIENT_ID` | Dedicated group deployment, approved role assignments/definitions, budget and Defender settings. Use just-in-time rights. |
| `dev-sql`, `prod-sql` | `AZURE_SQL_CLIENT_ID` | Read deployment outputs and migrate only the intended database with the contained Entra user. |
| `dev-release`, `prod-release` | `AZURE_RELEASE_CLIENT_ID` | Read deployment outputs, deploy the API, swap slots and obtain the site-specific publishing token. No migration or infrastructure rights. |

1. Restrict every environment to protected `master`. Require independent reviewers, prevent self-review and disable administrator bypass for **all production environments and both infrastructure apply environments**. Check plan support first. The [login guard](../.github/actions/azure/action.yml) requires a matching human approval for that exact environment in the [current run](https://docs.github.com/rest/actions/workflow-runs#get-the-review-history-for-a-workflow-run). Dispatch a new run for a retry. Protect workflow and script edits with code-owner review.
2. In each environment set only the relevant client ID plus `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` and `AZURE_OIDC_SUBJECT`. Use issuer `https://token.actions.githubusercontent.com` and Entra audience `api://AzureADTokenExchange`. Each client must trust **only its own exact subject**. No secrets are required in GitHub.
3. Determine the repository's [OIDC subject format](https://docs.github.com/en/actions/reference/security/oidc) before registering trust. For example, `prod-sql` can issue the legacy subject `repo:OWNER/REPO:environment:prod-sql` or the immutable form `repo:OWNER@OWNER_ID/REPO@REPO_ID:environment:prod-sql`. Replace placeholders with actual names and numeric IDs. Never infer the format solely from commit dates.
4. After separate authorization, the first run for each environment can be used for discovery by leaving its subject variable empty. The [identity check](../infra/scripts/check-identity.py) requests a diagnostic GitHub token with a separate audience, checks repository IDs, environment, branch and commit, and prints only the validated subject. The job stops before Azure login for that environment when the setting is absent or different. Earlier jobs in a release can still run. Only use this process when those jobs are approved. Register the exact observed value with Entra and set the matching GitHub environment variable. Unsupported custom subjects fail closed. Never paste a JWT into logs. Entra validates the real login token independently.
5. Set identical inputs in each stage's preview and apply environments. These include `SQL_ADMIN_GROUP`, `SQL_ADMIN_OBJECT_ID`, `DEPLOYMENT_EGRESS_IP` (dedicated shared egress IPv4 for that stage's separate deployment pools), `BUDGET_CONTACT` and `BUDGET_START` (first of month, UTC ISO 8601). Use matching tenant and subscription IDs and identical Bicep compiler versions. Pre-register providers separately. Verify preview permissions against the [Azure what-if requirements](https://learn.microsoft.com/azure/azure-resource-manager/templates/deploy-what-if).
6. Keep repository variable `HRMS_AZURE_ENABLED` unset outside approved windows. Only set `HRMS_INFRA_APPLY=true` in the authorized apply environment during an approved change. Clear it afterward. Restrict all deployment environments to trusted runners. Use independent ephemeral machines even when they share an egress IP.

Linux deployment runners need Bash, Python 3.10+, GitHub CLI, Azure CLI 2.76+ and Git. Preview and infrastructure pools need Bicep. SQL and release jobs verify both ZIPs with unzip and sha256sum. SQL pools need PowerShell 7 with System.Data.SqlClient. Release pools need Docker, curl and jq. The Windows x64 `hrms-test` runner uses the [local test prerequisites](../README.md#build-and-test), disposable HRMS_Test with snapshot reads, PowerShell 7, Windows PowerShell, Defender and OCR. Give the test runner no cloud credentials or development data.

### Validate the Linux inspector without Azure

On an isolated Ubuntu 24.04 x86-64 build runner with the packages listed in the
[release workflow](../.github/workflows/release.yml), run the following from the repository root.

```bash
out=$(mktemp -d)
bash infra/scripts/pack-inspector.sh "$out/inspector"
```

The script tests the bundled loader and native tools in a fresh directory per upload with the API's
minimal environment. Expect 16 PASS lines. Valid PNG, JPG, JPEG and two-page PDF cases must
produce readable pixels. Their four malformed counterparts and a 51-page PDF must exit with 22.
Three synthetic identifier cases must be rejected after OCR and three masked cases accepted, with a recognized suffix on PNG, JPEG and PDF. A separate incomplete bundle must return 23 for OCR failure, which the API maps to HTTP 503. The fixture font comes from fonts-dejavu-core.
An unexpected exit, timeout or wrong page count fails the package job. These checks
exercise local sanitization. Defender scanning and managed storage need separate approved dev checks.

### Release order

1. Run [HRMS release](../.github/workflows/release.yml) with `validate`. Require the .NET tests, replay check, Angular tests, audit, Linux publish, native worker fixture tests and ZIP hashes. External actions are pinned to full commit SHAs. For an update, verify the release against the upstream repository, resolve annotated tags to their commit, and review the diff before updating the SHA and version comment together.
2. After explicit approval use [Azure infrastructure](../.github/workflows/infrastructure.yml) with `preview` to inspect the proposal. For a change, dispatch `apply` on the reviewed commit. That run first publishes its own preview summary with resource actions, property paths, commit and plan digest. A separate reviewer must inspect this specific summary and inputs before approving the apply environment. The apply job recompiles and repeats what-if, then compares a fingerprint of the run, commit, stage, tenant, subscription, exact compiled template and parameters, and normalized resource changes. Changed inputs or state, missing approvals, reruns and disabled apply gates fail. Sensitive provider payloads stay out of workflow output. A second preview reduces drift risk but cannot make the Azure operation atomic. Retain the named deployment `hrms-dev` or `hrms-prod` for later output queries.
3. Complete the runtime prerequisites. A DBA must provision the SQL migration client as a contained external user using its service principal **object ID**, with rights limited to the target database. The migration client needs permission to create schemas, objects, roles, users, execute migrations and grant procedure access. Use temporary elevated database permissions during approved releases only. Use a separate operator for bootstrap.
4. Select `dev` to release to dev. The [deployment workflow](../.github/workflows/deploy.yml) validates SHA-256 checksums, runs the journalled SQL runner and a second dry run, then maps system identity object IDs to `hrms_web` and, in prod, `hrms_stage`. Unexpected identities or privileges stop execution. Review [runtime grants](../infra/sql/Grant-Runtime.sql) if an app is recreated. Never edit a journalled script or copy demo fixtures to Azure.
5. The workflow deploys the API ZIP through Azure CLI. The [static-site publisher](../infra/scripts/publish-web.sh) runs Microsoft’s Linux client by a verified SHA-256 image digest. It mounts the web bundle and event metadata only and receives a masked, site-specific [deployment token](https://learn.microsoft.com/azure/static-web-apps/build-configuration) fetched at runtime through OIDC. This token remains a reusable credential at Azure. No deployment password or token is stored in GitHub. Limit list access and rotate after exposure. For updates verify the manifest digest from Microsoft Container Registry, review the new image, and change the pin in a reviewed commit. Never fall back to a moving tag.
6. On an empty database grant a named operator temporary EXECUTE on `dbo.usp_Administrator_Bootstrap`. From an approved administrator workstation on the allowed network, verify the Azure CLI tenant and identity. Use the local API project’s **Manage User Secrets** for `Bootstrap:AzureServer` (exact SQL hostname), `Bootstrap:AzureDatabase`, `Bootstrap:Email`, a unique initial `Bootstrap:Password` and `Auth:BlockedHashesFile` pointing to a local copy of the reviewed corpus. Use Development locally and run `dotnet run --project hrms-backend/src/Hrms.Api -- bootstrap-azure`. This operator process uses an Entra CLI token, hashes the password and calls the existing one-time procedure. Remove bootstrap secrets, revoke the grant immediately and enroll MFA. No bootstrap HTTP endpoint exists.
7. Check browser login, refresh rotation, logout, MFA, reset, document round-trip, payroll export permissions, audit and masked telemetry with authorized synthetic data. Verify the direct production API host rejects public traffic. Inspect cookie attributes and the exact forwarded Origin through SWA. Confirm signing and data protection survive a restart. Recheck proxy rate limiting under expected load. Accept no trust-all forwarded headers.
8. After a successful restore drill and explicit prod authorization, prepare prod separately and run `promote`. It builds once, tests and deploys to dev, then requires separate production SQL and release reviews before applying migrations and promoting the same ZIPs. Plan for a delay between migrations and application deployment. Verify the dev result and commit before approving. Staging must pass readiness, health, 401 and origin rejection before swap. Public smoke also checks the SPA deep link, release SHA, 401 for a missing cookie with the correct origin and denial of direct API access.

## Backup, restore drill and rollback

- Before any change, record the UTC checkpoint, deployment run ID, ZIP checksums, SQL journal head, last restorable time, vault key versions and document version inventory in the protected change record. Keep a verified release artifact beyond GitHub’s 30-day window if required. Monitor backup failures and key expiry. Soft deletion and version history alone do not provide an independent regional backup.
- Use Azure SQL point-in-time restore into a **new isolated database** after approval. Keep email, scheduled expiry and normal users disconnected. Restrict access to the recovery team. Restore matching document versions and the protection ring into isolated storage. Retain the original PII secret versions, RSA wrapping key versions and application discriminator. Key Vault has 90-day soft delete and purge protection. Maintain protected vault backups and test recovery under Azure subscription and geography constraints.
- Compare journal hashes, row counts, locked payroll totals, maker-checker history, leave balances, scope permissions and audit continuity. Verify decryption of authorized sample documents without logging contents. Check orphaned files, data subject deletions and any post-checkpoint changes. Record actual data loss and elapsed recovery time. Reconcile payroll externally before reopening. Require owner sign-off before cutover or cleanup.
- If deployment fails before swap, leave live traffic on the current slot. For a failure after a successful swap the workflow attempts to swap back the API. Verify the outcome manually, especially on first deployment or cancellation. SWA and SQL do not roll back with a slot. For a frontend regression, use the last approved run’s verified `web.zip` through the same protected SWA publication step. Dev has no spare slot, so redeploy the last known good `api.zip` as well. Recheck the matching release and smoke endpoints.
- Require additive migrations compatible with both slot versions. Correct bad migrations with a reviewed forward script. For corruption, pause writes, restore and reconcile in isolation, then authorize cutover. Revoke restored sessions, rotate signing material if required and ensure old reset tokens and queued email cannot be replayed. Never overwrite a live database with an unverified restore. Repeat the release smoke and access checks before reopening.
