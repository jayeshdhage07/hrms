#Requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('hradmin','payroll','payroll02','manager01','manager02','manager03',
        'employee01','employee02','employee03','employee04','employee05')]
    [string] $CopyPassword
)

$ErrorActionPreference = 'Stop'
if ($CopyPassword) {
    $root = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'HRMS\Development'
    $file = if ($CopyPassword -eq 'payroll02') { 'demo-payroll-v1.dpapi' } else { 'demo-v1.dpapi' }
    $path = Join-Path $root $file
    if (!(Test-Path -LiteralPath $path)) { throw 'No demo credentials found under this Windows profile.' }
    Add-Type -AssemblyName System.Security
    $bytes = [System.Security.Cryptography.ProtectedData]::Unprotect(
        [IO.File]::ReadAllBytes($path), $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
    try {
        $data = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
        if (!$data.$CopyPassword) { throw 'Demo account not found.' }
        Set-Clipboard -Value $data.$CopyPassword
        Write-Output "Copied the initial password for $CopyPassword@hrms.example. Clear the clipboard after use."
    } finally {
        [Array]::Clear($bytes, 0, $bytes.Length)
        $data = $null
    }
    return
}

$project = Join-Path $PSScriptRoot '..\..\tools\Hrms.DemoSeeder\Hrms.DemoSeeder.csproj'
dotnet run --project $project --configuration Release -- seed
if ($LASTEXITCODE -ne 0) { throw 'Demo seed did not complete. See the previous message.' }
sqlcmd -S localhost -E -d HRMS_Dev -b -W -f 65001 -i (Join-Path $PSScriptRoot 'Verify-DemoData.sql')
if ($LASTEXITCODE -ne 0) { throw 'Demo verification failed.' }
