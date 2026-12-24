using System.Net;
using System.Net.Http.Json;
using Hrms.Application;

namespace Hrms.IntegrationTests;

public sealed partial class AuthenticationTests
{
    private const string Privacy = "/api/v1/privacy/";

    [Fact]
    public async Task Privacy_cases_are_personal_and_only_the_officer_can_decide()
    {
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync(Privacy+"requests")).StatusCode);
        await SignIn();
        await Create("users", new { email = Other, password });
        await SignIn(Other);
        Assert.Equal(HttpStatusCode.Forbidden, (await client.GetAsync(Privacy+"queue")).StatusCode);
        var opened = await client.PostAsJsonAsync(Privacy+"requests",new PrivacyRequest("Correction"));
        var id = await opened.Content.ReadFromJsonAsync<int>();
        var personal = await client.GetFromJsonAsync<Page<PrivacyCase>>(Privacy+"requests");
        var item = Assert.Single(personal!.Items);
        Assert.Equal(id,item.CaseId);
        var url = Privacy+"queue/"+id;
        var edit = new PrivacyDecision("Review",item.RowVer);
        Assert.Equal(HttpStatusCode.Forbidden,(await client.PostAsJsonAsync(url,edit)).StatusCode);
        await SignIn();
        Assert.DoesNotContain((await client.GetFromJsonAsync<Page<PrivacyCase>>(Privacy+"requests"))!.Items,x=>x.CaseId==id);
        (await client.PostAsJsonAsync(url,edit)).EnsureSuccessStatusCode();
        await SignIn(Other);
        Assert.Equal("Review",Assert.Single((await client.GetFromJsonAsync<Page<PrivacyCase>>(Privacy+"requests"))!.Items).Stage);
    }

    [Fact]
    public async Task Consent_requires_the_notice_version_the_employee_viewed()
    {
        await SignIn();
        var response = await client.PostAsJsonAsync(Privacy+"requests",new PrivacyRequest("Consent"));
        Assert.Equal(HttpStatusCode.Conflict,response.StatusCode);
    }

    [Fact]
    public async Task Retention_hold_blocks_completion()
    {
        await SignIn();
        var response = await client.PostAsJsonAsync(Privacy+"queue",new PrivacyRequest("Retention","Documents",new(2025,1,1)));
        var id = await response.Content.ReadFromJsonAsync<int>();
        async Task<HttpResponseMessage> Decide(string stage)
        {
            var page = await client.GetFromJsonAsync<Page<PrivacyCase>>(Privacy+"queue");
            return await client.PostAsJsonAsync(Privacy+"queue/"+id,
                new PrivacyDecision(stage,page!.Items.Single(x=>x.CaseId==id).RowVer));
        }
        (await Decide("Hold")).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict,(await Decide("Completed")).StatusCode);
    }
}
