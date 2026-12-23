using Hrms.Application;
using Hrms.Application.Features.Time;

namespace Hrms.UnitTests;

public class TimeTests
{
    [Fact]
    public void Quoted_csv_maps_custom_columns_and_crosses_utc_year()
    {
        var result = BiometricCsv.Parse(new("Stamp,Dir,Code,Reader\n2025-01-01 00:01,IN,E1,\"A,1\"",
            "Code","Stamp","Dir","Reader",false));
        Assert.Empty(result.Errors);
        var punch = Assert.Single(result.Rows);
        Assert.Equal("A,1",punch.DeviceId);
        Assert.Equal(new DateTime(2024,12,31,18,31,0,DateTimeKind.Utc),punch.AtUtc);
    }

    [Theory]
    [InlineData("2025-02-29 09:00,IN,E1,D")]
    [InlineData("2024-02-29 09:00,BREAK,E1,D")]
    [InlineData("invalid,row")]
    public void Reject_bad_import_lines(string line)
    {
        var result = BiometricCsv.Parse(new("Stamp,Dir,Code,Reader\n"+line,"Code","Stamp","Dir","Reader",true));
        Assert.Empty(result.Rows);
        Assert.Equal(2,Assert.Single(result.Errors).LineNumber);
    }

    [Fact]
    public void Validate_overnight_times_and_half_day_range()
    {
        var shift = new ShiftEdit("S","Night",new(22,0,0),new(6,0,0),true,0,true);
        TimeRules.Check(shift);
        Assert.Throws<RequestFailure>(() => TimeRules.Check(shift with { EndsNextDay=false }));
        var request = new LeaveEdit(1,new(2024,2,29),new(2024,3,1),"AM","Test");
        Assert.Throws<RequestFailure>(() => TimeRules.Check(request));
        TimeRules.Check(request with { Portion="Full" });
    }
}
