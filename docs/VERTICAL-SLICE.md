# Organisation and employee feature guide

Use the employee directory as the reference when adding a domain. Follow one request all the way from a route to the database and its tests. Keep business rules, request validation and result shapes together under the domain feature. Register infrastructure and authorization at the API boundary.

## Trace a request

| Layer | Reference | Responsibility |
|---|---|---|
| Route | [EmployeeRoutingModule](../hrms-front-end/src/app/features/employees/employee-routing.module.ts) | Lazy NgModule, named permission, separate list, profile and edit views |
| Screen | [DirectoryComponent](../hrms-front-end/src/app/features/employees/directory.component.ts) | Typed controls, scope-aware navigation, OnPush signals, loading, empty and retry states |
| Shared UI | [Listing and Operation](../hrms-front-end/src/app/shared/listing.ts), [list controls](../hrms-front-end/src/app/shared/list-tools.component.ts) | Paging, sorting, search, busy and error state, cancellation of superseded reads |
| Typed client | [EmployeeService](../hrms-front-end/src/app/features/employees/employee.service.ts) | Relative versioned URLs, typed bodies and responses. Bearer and refresh handling stay in CoreModule. |
| HTTP | [EmployeesController](../hrms-backend/src/Hrms.Api/Controllers/EmployeesController.cs) | Permission policy, route, authenticated actor, cancellation and status code |
| Application | [Employees](../hrms-backend/src/Hrms.Application/Features/Employees/Employees.cs) | Feature contracts, validators, allowed sort fields, use cases and persistence interface |
| Infrastructure | [EmployeeStore](../hrms-backend/src/Hrms.Infrastructure/Persistence/EmployeeStore.cs) | Explicit parameter selection, Dapper, stored procedure calls and mapping |
| SQL | [015](../hrms-backend/database/015_employee_search.sql), [009](../hrms-backend/database/009_employee_procedures.sql) | Check scope, validate current state, transact writes, check versions and audit |
| Verification | [API tests](../hrms-backend/tests/Hrms.IntegrationTests/WorkforceTests.cs), [UI tests](../hrms-front-end/src/app/features/workforce.spec.ts) | Synthetic accounts and records, isolated transactions, denial paths, navigation and form behavior |

Organisation shares one implementation for the three masters. Concrete controller routes select a fixed master enum. Location alone has city and state code. Employee forms reuse the same typed master client for lookup. Do not turn request strings into procedure names, sort expressions or storage paths.

## How to extend the pattern

1. Define the write contract separately from query results. Only accept editable fields. Give protected data its own permission and API response. Attach the feature to the appropriate role grants in a new numbered migration when needed.
2. Add a controller with a permission policy and `CurrentUser.Id`. Resolve grants through the live session. Leave role-name checks out of application logic. Register dependencies in [Workforce.cs](../hrms-backend/src/Hrms.Api/Workforce.cs) or the new domain's composition file.
3. Use the SQL access check inside every procedure. For an employee record, pass the target employee ID as well as the actor. Filter rows through the scope function before counting or paging. Resolve the owner of nested objects from SQL. Check again when writing after slow operations such as scanning.
4. Return a total result set followed by the requested page. Cap pages at 100. Bind a known sort key and a direction, then add a stable ID tie-breaker. Test the total on an empty page. Return an ID and eight-byte RowVer on save. Carry the original version in update and retirement requests and treat HTTP 409 as a reload decision.
5. Use typed reactive forms and feature services. Keep the route guard and menu aligned with server permissions. Use record scope to hide inappropriate controls. Server checks remain authoritative. Handle 400, 401, 403, 404, 409, transport errors and busy/empty states. Never retry a write automatically after a conflict.
6. Add unit tests for validation, integration tests for authorization and database changes, and Angular tests for navigation and form behavior. Use the [verification sequence](DATABASE.md) to dry-run, apply, replay and rerun scripts on a development database. Update the progress log with measured results.

## Phase 5 API reference

All paths start at `/api/v1`. For lists use `search`, `sort`, `descending`, `pageNumber` and `pageSize` (default 20). Date-only inputs use `yyyy-MM-dd`. DELETE takes a JSON body containing `rowVer`. New or changed records return `id` and base64 `rowVer`.

| Resource | Operations | Permission |
|---|---|---|
| `/locations`, `/departments`, `/designations` | GET list and GET by ID, filter by isActive | Org.Read |
| Same masters | POST, PATCH by ID, including deactivation | Org.Manage |
| `/employees`, `/employees/{id}`, `/employees/me` | GET directory, profile or linked employee. Filter by locationId, departmentId, designationId or managersOnly. | Employee.Read.All, Team or Own |
| `/employees` and `/employees/{id}` | POST, PATCH, DELETE | Employee.Write, All required for creation |
| `/employees/{id}/history` | GET, POST a prior assignment | History.Read, Employee.Write respectively |
| `/employees/{id}/identity` | GET, PUT gender and birth date | Identity.Read, Identity.Manage |
| `/employees/{id}/bank`, `/employees/{id}/statutory` | GET using optional asOf date in IST, PUT new period or edit existing one | Identity.Read, Identity.Manage. Preserving protected values during edits also needs read access. |
| `/employees/{id}/documents` | GET, POST multipart file, documentType, isIdentity, releasedToEmployee and redactionConfirmed | Document.Read, Document.Manage |
| `/documents/{id}/content` and `/documents/{id}` | GET attachment, DELETE to retire | Document.Read, Document.Manage |

Self maps to Own. Team means current direct reports. A manager needs separate Own rights to see their own profile. Combining the grants does not confer wider access to identity, bank, statutory, history or documents. Unlinked accounts only receive All grants. Employee creation records the initial assignment. Assignment changes require the effective date. Backfill earlier history separately. Resolve direct reports and deactivate linked users before retiring an employee.

## Sensitive values and documents

Development uses a 32-byte random key in the API's user-secrets. Keep the active version and every older key needed for retained data. Changing an existing version's bytes makes its data unreadable. For rotation, add a new alphanumeric version to `Pii:Keys`, update `Pii:ActiveVersion` and retain previous keys. Outside Development the managed identity reads `hrms-pii` from `Pii:VaultUri` in Azure Key Vault. Its secret values are base64-encoded 32-byte keys. Reads use the exact secret version recorded with each row. Keep development and production data separate.

Each field uses AES-256-GCM with a random nonce. Associated data binds the key version, employee and purpose. Responses mask PAN, UAN, ESI and account numbers. Only supply the final four digits of Aadhaar. Blank identifiers on an edit retain the previous values. Close an existing period before creating a new one. Dates must not overlap.

The [storage interface](../hrms-backend/src/Hrms.Application/Features/Documents/DocumentService.cs) uses generated identifiers. The Windows implementation uses private per-user local application data. File names from requests are never storage paths. The upload flow checks permission, size, media type, signature, Windows Defender, Windows image/PDF decoding and OCR before encrypting and registering a file. Failed inspection blocks registration. A failed registration triggers file cleanup. Reconcile private objects against SQL after interrupted writes. Retirement retains the encrypted file and historical metadata. Each upload of the same type gets a new version. Release is per version. Identity documents require identity permissions too.

Only upload documents reviewed and permanently redacted at source. OCR and numeric pattern checks are safeguards with false positives and false negatives. They cannot prove redaction, especially for poor scans, hidden content and unsupported languages. Do not use real Aadhaar originals. Require a production content review and an approved retention policy before handling live documents. A future private Blob implementation can replace `IDocumentStorage` without changing the controller or domain contracts. Keep authorized downloads behind the API.
