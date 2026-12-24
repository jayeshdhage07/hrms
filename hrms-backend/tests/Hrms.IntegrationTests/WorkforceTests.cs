using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Security.Cryptography;
using Hrms.Application;
using Hrms.Application.Features;
using Hrms.Application.Features.Bank;
using Hrms.Application.Features.Documents;
using Hrms.Application.Features.Employees;
using Hrms.Application.Features.EmploymentHistory;
using Hrms.Application.Features.Organisation;
using Hrms.Application.Features.Statutory;
using Hrms.Domain;
using Microsoft.Extensions.DependencyInjection;

namespace Hrms.IntegrationTests;

public sealed partial class AuthenticationTests
{
    private const string Base = "/api/v1/";
    private const string Employees = Base + "employees";
    private readonly string testFolder = Path.Combine(Path.GetTempPath(), "hrms-" + Guid.NewGuid().ToString("N"));
    private readonly string prefix = Guid.NewGuid().ToString("N")[..10];

    private sealed class TestKeys : IDataKeys
    {
        private readonly byte[] key = RandomNumberGenerator.GetBytes(32);
        public Task<DataKey> Resolve(string? version, CancellationToken ct) =>
            Task.FromResult(new DataKey("test", key.ToArray()));
    }

    private async Task<string> GrantRole(string name, int? employeeId = null)
    {
        await SignIn();
        var email = $"{Guid.NewGuid():N}@example.invalid";
        var id = await Create("users", new { email, employeeId, password });
        var path = Base + "users/" + id;
        var account = await client.GetFromJsonAsync<Account>(path);
        var roles = await client.GetFromJsonAsync<Page<Role>>(Base + "roles?pageSize=100");
        var assignment = new { account!.RowVer, roleIds = new[] { roles!.Items.Single(r => r.Name == name).RoleId } };
        (await client.PutAsJsonAsync(path + "/roles", assignment)).EnsureSuccessStatusCode();
        return email;
    }

    private async Task<EmployeeEdit> SetupWorkforce()
    {
        await SignIn(await GrantRole("HRAdmin"));
        var location = await Create("locations", new { code = prefix, name = "पुणे", city = "Pune", stateCode = "MH", isActive = true });
        var department = await Create("departments", new { code = prefix, name = "Operations", isActive = true });
        var designation = await Create("designations", new { code = prefix, name = "Lead", isActive = true });
        return new(prefix, "Test", "Employee", prefix + "@example.invalid", "Permanent", location, department,
            designation, null, null, null, null, new(2020, 1, 1), new(1990, 1, 1), "O");
    }

    private static Task<HttpResponseMessage> DeleteVersion(HttpClient http, string path, byte[] rowVer) =>
        http.SendAsync(new HttpRequestMessage(HttpMethod.Delete, path) { Content = JsonContent.Create(new { rowVer }) });

    [Fact]
    public async Task Workforce_crud_sort_totals_and_history()
    {
        var edit = await SetupWorkforce();
        var path = Base + "locations/" + edit.LocationId;
        var location = await client.GetFromJsonAsync<MasterRow>(path);
        Assert.Equal("पुणे", location!.Name);
        (await client.PatchAsJsonAsync(path, location with { Name = "Pune" })).EnsureSuccessStatusCode();
        Assert.Single((await client.GetFromJsonAsync<Page<MasterRow>>(Base + "locations?sort=City&search=" + prefix))!.Items);
        var id = await Create("employees", edit);
        path = Employees + "/" + id;
        var profile = await client.GetFromJsonAsync<Employee>(path);
        Assert.Equal("Pune", profile!.LocationName);
        var change = edit with { RowVer = profile.RowVer, Gender = null, DateOfBirth = null, DateOfJoining = null,
            EmploymentType = "Contract", EffectiveFrom = new(2022, 1, 1) };
        (await client.PatchAsJsonAsync(path, change)).EnsureSuccessStatusCode();
        (await client.PostAsJsonAsync(path + "/history", new PriorAssignment(new(2021, 1, 1), "Intern",
            edit.LocationId, edit.DepartmentId, edit.DesignationId, null, null))).EnsureSuccessStatusCode();
        var history = await client.GetFromJsonAsync<Page<Assignment>>(path + "/history?pageSize=2");
        Assert.Equal(3, history!.Total);
        Assert.Equal("Contract", history.Items.First().EmploymentType);
        var current = await client.GetFromJsonAsync<Employee>(path);
        (await DeleteVersion(client, path, current!.RowVer)).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.NotFound, (await client.GetAsync(path)).StatusCode);
    }

    [Theory]
    [InlineData("Manager", 2)]
    [InlineData("Employee", 1)]
    public async Task Workforce_directory_scope_resists_cross_user_lookup(string role, int total)
    {
        var edit = await SetupWorkforce();
        var lead = await Create("employees", edit);
        var subordinate = await Create("employees", edit with { EmployeeCode = prefix + "B", FirstName = "Zed",
            ManagerId = lead, WorkEmail = prefix + "b@example.invalid" });
        var outside = await Create("employees", edit with { EmployeeCode = prefix + "C", WorkEmail = prefix + "c@example.invalid" });
        await SignIn(await GrantRole(role, lead));
        var self = await client.GetFromJsonAsync<Employee>(Employees + "/me");
        Assert.Equal(lead, self!.EmployeeId);
        var list = await client.GetFromJsonAsync<Page<Employee>>(Employees + "?sort=Name&descending=true&pageSize=1&search=" + prefix);
        Assert.Equal(total, list!.Total);
        Assert.Equal(total == 2 ? subordinate : lead, Assert.Single(list.Items).EmployeeId);
        var empty = await client.GetFromJsonAsync<Page<Employee>>(Employees + "?pageNumber=9&search=" + prefix);
        Assert.Empty(empty!.Items);
        Assert.Equal(total, empty.Total);
        Assert.Equal(HttpStatusCode.Forbidden, (await client.PostAsJsonAsync(Employees, edit)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await client.GetAsync(Employees + "/" + outside + "?actorUserId=" + adminId)).StatusCode);
    }

    [Fact]
    public async Task Workforce_protected_reads_mask_identifiers_and_reject_full_aadhaar()
    {
        var edit = await SetupWorkforce();
        var id = await Create("employees", edit);
        var path = Employees + "/" + id;
        var identity = await client.GetFromJsonAsync<Identity>(path + "/identity");
        (await client.PutAsJsonAsync(path + "/identity", new IdentityEdit("F", new(1991, 1, 1), identity!.RowVer))).EnsureSuccessStatusCode();
        var bank = new BankEdit(null, "000011112222", "Test Bank", "TEST0000123", new(2020, 1, 1), null, null);
        (await client.PutAsJsonAsync(path + "/bank", bank)).EnsureSuccessStatusCode();
        var view = await client.GetFromJsonAsync<BankView>(path + "/bank");
        Assert.Equal("••••2222", view!.Account);
        (await client.PutAsJsonAsync(path + "/bank", bank with { Id = view.Id, RowVer = view.RowVer,
            Account = null, BankName = "Renamed" })).EnsureSuccessStatusCode();
        Assert.Equal(view.Account, (await client.GetFromJsonAsync<BankView>(path + "/bank"))!.Account);
        var raw = await scope.ServiceProvider.GetRequiredService<IBank>().GetBank((await client.GetFromJsonAsync<Profile>(Base + "auth/me"))!.UserId, id, new(2022, 1, 1), default);
        Assert.True(raw.AccountCiphertext.Length > 28);
        var stat = new StatutoryEdit(null, "ABCDE1234F", "1234", "123456780000", "1111222233", new(2020, 1, 1), null, null);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.PutAsJsonAsync(path + "/statutory", stat with { AadhaarLast4 = "123456789012" })).StatusCode);
        (await client.PutAsJsonAsync(path + "/statutory", stat)).EnsureSuccessStatusCode();
        var statutory = await client.GetFromJsonAsync<StatutoryView>(path + "/statutory");
        Assert.Equal("••••234F", statutory!.Pan);
        Assert.Equal("••••0000", statutory.Uan);
        Assert.Equal("••••2233", statutory.Esi);
        await SignIn();
        Assert.Equal(HttpStatusCode.Forbidden, (await client.GetAsync(path + "/bank")).StatusCode);
    }

    [Fact]
    public async Task Workforce_unauthorized_and_invalid_queries_never_load_records()
    {
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync(Employees)).StatusCode);
        await SignIn();
        Assert.Equal(HttpStatusCode.BadRequest, (await client.GetAsync(Employees + "?sort=NotAColumn")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await client.GetAsync(Employees + "?pageSize=101")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await client.PostAsJsonAsync(Base + "locations", new { })).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await client.GetAsync(Employees + "/me")).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await client.GetAsync(Base + "documents/1/content")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await client.GetAsync(Base + "departments/2147483647")).StatusCode);
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public async Task Workforce_rejects_duplicate_codes_and_stale_edits(bool duplicate)
    {
        var edit = await SetupWorkforce();
        var id = await Create("employees", edit);
        var path = Employees + "/" + id;
        var row = await client.GetFromJsonAsync<Employee>(path);
        var update = edit with { RowVer = row!.RowVer, DateOfBirth = null, Gender = null, DateOfJoining = null,
            LastName = "Updated" };
        (await client.PatchAsJsonAsync(path, update)).EnsureSuccessStatusCode();
        var conflict = duplicate ? await client.PostAsJsonAsync(Employees, edit with { WorkEmail = Other }) :
            await client.PatchAsJsonAsync(path, update);
        Assert.Equal(HttpStatusCode.Conflict, conflict.StatusCode);
    }

    [Fact]
    public async Task Workforce_manager_cannot_read_team_bank_details()
    {
        var edit = await SetupWorkforce();
        var lead = await Create("employees", edit);
        var staff = await Create("employees", edit with { EmployeeCode = prefix + "S", ManagerId = lead, WorkEmail = Other });
        await SignIn(await GrantRole("Manager", lead));
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync(Employees + "/" + staff)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden, (await client.GetAsync(Employees + "/" + staff + "/bank")).StatusCode);
    }

    [Fact]
    public async Task Workforce_documents_release_only_the_authorized_version()
    {
        var edit = await SetupWorkforce();
        var id = await Create("employees", edit);
        var path = Employees + "/" + id + "/documents";
        // Two versions of one synthetic document, with different release decisions.
        var jpeg = Convert.FromBase64String("/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMUFRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBT/wAARCAAUABQDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD8qqKKKACiiigAooooAKKKKAP/2Q==");
        var pdf = SamplePdf();
        foreach (var (data, media, extension, released) in new[]
            { (jpeg, "image/jpeg", "jpg", false), (pdf, "application/pdf", "pdf", true) })
        {
            using var form = new MultipartFormDataContent();
            var file = new ByteArrayContent(data);
            file.Headers.ContentType = new MediaTypeHeaderValue(media);
            form.Add(file, "file", "test." + extension);
            form.Add(new StringContent("Letter"), "documentType");
            form.Add(new StringContent("true"), "redactionConfirmed");
            form.Add(new StringContent("true"), "isIdentity");
            form.Add(new StringContent(released.ToString()), "releasedToEmployee");
            var saved = await client.PostAsync(path, form);
            Assert.True(saved.StatusCode == HttpStatusCode.Created, $"{extension} upload returned {saved.StatusCode}");
        }
        var all = await client.GetFromJsonAsync<Page<Document>>(path);
        Assert.Equal(2, all!.Total);
        var restricted = all.Items.Single(d => !d.ReleasedToEmployee);
        await SignIn(await GrantRole("Employee", id));
        var own = await client.GetFromJsonAsync<Page<Document>>(path);
        var releasedDoc = Assert.Single(own!.Items);
        Assert.Equal(1, own.Total);
        Assert.Equal(2, releasedDoc.VersionNumber);
        var clean = await scope.ServiceProvider.GetRequiredService<IFileInspector>().Inspect(pdf, "pdf", default);
        Assert.NotEqual(pdf, clean);
        Assert.Contains("/PageImage", System.Text.Encoding.ASCII.GetString(clean));
        Assert.Equal(clean, await client.GetByteArrayAsync(Base + $"documents/{releasedDoc.EmployeeDocumentId}/content"));
        var hidden = await client.GetAsync(Base + $"documents/{restricted.EmployeeDocumentId}/content");
        Assert.Equal(HttpStatusCode.NotFound, hidden.StatusCode);
    }

    private static byte[] SamplePdf()
    {
        var pdf = new System.Text.StringBuilder("%PDF-1.4\n");
        var offsets = new List<int>();
        foreach (var obj in new[]
        {
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /Resources << >> /MediaBox [0 0 300 300] /Contents 4 0 R >>",
            "<< /Length 4 >>\nstream\nq Q\nendstream",
        })
        {
            offsets.Add(pdf.Length);
            pdf.Append($"{offsets.Count} 0 obj\n{obj}\nendobj\n");
        }
        var xref = pdf.Length;
        pdf.Append("xref\n0 5\n0000000000 65535 f \n");
        foreach (var pos in offsets) pdf.Append($"{pos:D10} 00000 n \n");
        pdf.Append($"trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n");
        return System.Text.Encoding.ASCII.GetBytes(pdf.ToString());
    }

    [Fact]
    public async Task Workforce_document_upload_download_and_retirement()
    {
        var edit = await SetupWorkforce();
        var id = await Create("employees", edit);
        var path = Employees + "/" + id + "/documents";
        var png = Convert.FromBase64String("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=");
        async Task<HttpResponseMessage> Upload(byte[] contents)
        {
            using var form = new MultipartFormDataContent();
            var part = new ByteArrayContent(contents);
            part.Headers.ContentType = new MediaTypeHeaderValue("image/png");
            form.Add(part, "file", "fixture.png");
            form.Add(new StringContent("Offer"), "documentType");
            form.Add(new StringContent("true"), "redactionConfirmed");
            form.Add(new StringContent("false"), "isIdentity");
            form.Add(new StringContent("false"), "releasedToEmployee");
            return await client.PostAsync(path, form);
        }
        Assert.Equal(HttpStatusCode.UnsupportedMediaType, (await Upload([0, 1, 2])).StatusCode);
        Assert.Equal(HttpStatusCode.UnprocessableEntity, (await Upload([..png[..8], .."1234 5678 9012"u8.ToArray(), ..png[8..]])).StatusCode);
        var response = await Upload(png);
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var row = Assert.Single((await client.GetFromJsonAsync<Page<Document>>(path))!.Items);
        var doc = Base + "documents/" + row.EmployeeDocumentId;
        var clean = await scope.ServiceProvider.GetRequiredService<IFileInspector>().Inspect(png, "png", default);
        Assert.Equal(clean, await client.GetByteArrayAsync(doc + "/content"));
        var encrypted = await File.ReadAllBytesAsync(Assert.Single(Directory.GetFiles(testFolder, "*.bin")));
        Assert.NotEqual(png, encrypted);
        Assert.NotEqual(clean, encrypted);
        (await DeleteVersion(client, doc, row.RowVer)).EnsureSuccessStatusCode();
        Assert.Empty((await client.GetFromJsonAsync<Page<Document>>(path))!.Items);
        Assert.Equal(HttpStatusCode.NotFound, (await client.GetAsync(doc + "/content")).StatusCode);
    }
}
