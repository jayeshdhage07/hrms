#Requires -Version 5.1
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$project = Join-Path $PSScriptRoot 'src/Hrms.Api'
$address = (Read-Host 'First SuperAdmin email').Trim()
$secret = Read-Host 'New password (15 to 128 characters)' -AsSecureString
$repeat = Read-Host 'Confirm password' -AsSecureString
$previousEncoding = $OutputEncoding
$stored = $false
try {
    $credential = [System.Net.NetworkCredential]::new($address, $secret)
    if ($secret.Length -lt 15 -or $secret.Length -gt 128 -or
        ![string]::Equals($credential.Password, [System.Net.NetworkCredential]::new('', $repeat).Password,
            [StringComparison]::Ordinal)) {
        throw 'Check the password length and confirmation.'
    }
    # Pipe JSON over stdin so the password never appears in the shell history or process arguments.
    $OutputEncoding = [Text.UTF8Encoding]::new($false)
    @{ Bootstrap = @{ Email = $address; Password = $credential.Password } } |
        ConvertTo-Json -Compress | dotnet user-secrets set --project $project
    if ($LASTEXITCODE -ne 0) { throw 'Unable to store bootstrap user-secrets.' }
    $stored = $true
    dotnet run --project $project --launch-profile http -- bootstrap
    if ($LASTEXITCODE -ne 0) { throw 'Bootstrap failed. Check the API output above.' }
} finally {
    $OutputEncoding = $previousEncoding
    $credential = $null
    $secret.Dispose()
    $repeat.Dispose()
    if ($stored) {
        foreach ($key in 'Bootstrap:Password', 'Bootstrap:Email') {
            dotnet user-secrets remove $key --project $project
            if ($LASTEXITCODE -ne 0) { Write-Warning "Remove $key from the API user-secrets manually." }
        }
    }
}
