#Requires -Version 5.1
# Development only. Refuse to overwrite an existing encryption key or version.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$project = Join-Path $PSScriptRoot 'src/Hrms.Api'
$id = ([xml](Get-Content -Raw -LiteralPath (Join-Path $project 'Hrms.Api.csproj'))).Project.PropertyGroup.UserSecretsId
$path = Join-Path ([Environment]::GetFolderPath('ApplicationData')) "Microsoft\UserSecrets\$id\secrets.json"
if (Test-Path -LiteralPath $path) {
    try { $existing = [IO.File]::ReadAllText($path) | ConvertFrom-Json -ErrorAction Stop }
    catch { throw 'Cannot read local user-secrets. No changes made.' }
    if ($existing.PSObject.Properties.Name -match '^Pii(:|$)') {
        Write-Output 'PII configuration already exists. No changes made.'
        return
    }
}
$bytes = New-Object byte[] 32
$rng = [Security.Cryptography.RandomNumberGenerator]::Create()
try {
    $rng.GetBytes($bytes)
    @{ Pii = @{ ActiveVersion = 'v1'; Keys = @{ v1 = [Convert]::ToBase64String($bytes) } } } |
        ConvertTo-Json -Depth 4 -Compress | dotnet user-secrets set --project $project
    if ($LASTEXITCODE -ne 0) { throw 'Secret setup failed.' }
    Write-Output 'Development data key v1 initialized. Preserve it for as long as encrypted records exist.'
} finally {
    [Array]::Clear($bytes, 0, $bytes.Length)
    $rng.Dispose()
}
