#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('dev','prod')][string]$Stage)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$group = "rg-hrms-$Stage-cin"
$raw = az deployment group show --resource-group $group --name "hrms-$Stage" --query properties.outputs --output json
if ($LASTEXITCODE) { throw 'Cannot read infrastructure deployment.' }
$resources = $raw | ConvertFrom-Json
$server = $resources.sqlHost.value
$db = $resources.database.value
$ids = @($resources.appPrincipals.value)
if ($server -cnotmatch "^sql-hrms-$Stage-[a-z0-9]+\.database\.windows\.net\z" -or
    $db -ine "HRMS_$Stage" -or $ids.Count -ne (1 + [int]($Stage -eq 'prod'))) { throw 'Unexpected deployment.' }
$runner = Join-Path $PSScriptRoot '../../hrms-backend/database/Run-Database.ps1'
& $runner -Azure -Server $server -Database $db
& $runner -Azure -Server $server -Database $db -DryRun
$conn = [System.Data.SqlClient.SqlConnection]::new("Server=tcp:$server,1433;Database=$db;Encrypt=True;TrustServerCertificate=False")
try {
    $conn.AccessToken = az account get-access-token --resource https://database.windows.net/ --query accessToken --output tsv
    if ($LASTEXITCODE -or !$conn.AccessToken) { throw 'SQL token request failed.' }
    $conn.Open()
    for ($i = 0; $i -lt $ids.Count; $i++) {
        $command = $conn.CreateCommand()
        try {
            $command.CommandText = Get-Content (Join-Path $PSScriptRoot '../sql/Grant-Runtime.sql') -Raw
            $command.Parameters.Add('@Name',[Data.SqlDbType]::NVarChar,128).Value = @('hrms_web','hrms_stage')[$i]
            $command.Parameters.Add('@ObjectId',[Data.SqlDbType]::UniqueIdentifier).Value = [Guid]$ids[$i]
            [void]$command.ExecuteNonQuery()
        } finally { $command.Dispose() }
    }
} finally { $conn.Dispose() }
