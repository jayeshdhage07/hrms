#Requires -Version 5.1
[CmdletBinding()]
param([switch] $Preview)

$ErrorActionPreference = 'Stop'
$project = Join-Path $PSScriptRoot '..\..\tools\Hrms.DemoSeeder\Hrms.DemoSeeder.csproj'
$mode = if ($Preview) { 'payroll-preview' } else { 'payroll' }
dotnet run --project $project --configuration Release -- $mode
if ($LASTEXITCODE -ne 0) { throw 'Payroll and exits seed stopped. See the previous message.' }
if (!$Preview) {
    sqlcmd -S lpc:localhost -E -C -d HRMS_Dev -b -W -f 65001 -i (Join-Path $PSScriptRoot 'Verify-DemoData.sql')
    if ($LASTEXITCODE -ne 0) { throw 'Demo verification failed.' }
}
