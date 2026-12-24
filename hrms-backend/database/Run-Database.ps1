#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string] $Server,
    [Parameter(Mandatory)][ValidatePattern('^[A-Za-z][A-Za-z0-9_]{0,127}$')][string] $Database,
    [switch] $Azure,
    [switch] $CheckJournal,
    [switch] $VerifyReplay,
    [switch] $DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ($CheckJournal -and ($DryRun -or $VerifyReplay)) { throw 'CheckJournal cannot run migrations or replay.' }
$utf8 = [Text.UTF8Encoding]::new($false, $true)

# Only numbered files in this directory participate. Keep file bytes and hash in sync.
$files = @(Get-ChildItem -LiteralPath $PSScriptRoot -File -Filter '*.sql' | Sort-Object Name)
if (!$files.Count) { throw 'No migration files found.' }
$hash = [Security.Cryptography.SHA256]::Create()
try {
    $scripts = @(
        foreach ($file in $files) {
            if ($file.Name -cnotmatch '^([0-9]{3})_[A-Za-z0-9_]+\.sql$') {
                throw "Unexpected SQL filename: $($file.Name)"
            }
            $number = [int]$Matches[1]
            $sql = [IO.File]::ReadAllText($file.FullName, $utf8).Replace("`r`n", "`n")
            if ($sql -match '(?im)^[ \t]*(?:USE\s|:[a-z]|GO\s+[0-9])') {
                throw "Unsupported database switch or SQLCMD directive in $($file.Name)"
            }
            [pscustomobject]@{
                Number = $number
                Name = $file.Name
                Digest = [BitConverter]::ToString($hash.ComputeHash($utf8.GetBytes($sql))).Replace('-', '')
                Batches = @($sql -split '(?im)^[ \t]*GO[ \t]*(?:--[^\n]*)?$' | Where-Object { $_.Trim() })
            }
        }
    )
} finally { $hash.Dispose() }

for ($i = 0; $i -lt $scripts.Count; $i++) {
    if ($scripts[$i].Number -ne $i + 1 -or !$scripts[$i].Batches.Count) {
        throw "Expected nonempty, consecutive migrations from 001. Check $($scripts[$i].Name)."
    }
}

$settings = [System.Data.SqlClient.SqlConnectionStringBuilder]::new()
# Local Windows shared memory never leaves this host. Require validated TLS elsewhere.
if ($Server -eq 'localhost') { $settings['Data Source'] = 'lpc:localhost' }
else { $settings['Data Source'] = $Server; $settings['Encrypt'] = $true }
$settings['Initial Catalog'] = $Database
if ($Azure) {
    if ($Server -cnotmatch '^sql-hrms-(dev|prod)-[a-z0-9]+\.database\.windows\.net\z' -or
        $Database -ine "HRMS_$($Matches[1])") { throw 'Invalid Azure SQL target.' }
    $settings['TrustServerCertificate'] = $false
} else {
    if ($Server -like '*.database.windows.net*') { throw 'Use -Azure for Azure SQL.' }
    $settings['Integrated Security'] = $true
}
$settings['Application Name'] = 'HRMS database migrations'
$connection = [System.Data.SqlClient.SqlConnection]::new($settings.ConnectionString)
if ($Azure) {
    $connection.AccessToken = az account get-access-token --resource https://database.windows.net/ --query accessToken --output tsv
    if ($LASTEXITCODE -ne 0 -or !$connection.AccessToken) { throw 'SQL token request failed.' }
}
$transaction = $null
$command = $connection.CreateCommand()
$command.CommandTimeout = 120
$stage = 'connection'
try {
    $connection.Open()
    $stage = 'migration history'
    if ($CheckJournal) {
        # This path never enters Begin.sql, which may create a missing journal.
        $command.CommandText = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'runner/Read-Journal.sql'), $utf8)
    } else {
        $transaction = $connection.BeginTransaction()
        $command.Transaction = $transaction
        $command.CommandText = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'runner/Begin.sql'), $utf8)
    }
    $reader = $command.ExecuteReader()
    $applied = 0
    try {
        while ($reader.Read()) {
            if ($applied -ge $scripts.Count) { throw 'Missing applied migration file.' }
            $fileInfo = $scripts[$applied]
            if ($reader.GetInt32(0) -ne $fileInfo.Number -or $reader.GetString(1) -cne $fileInfo.Name -or
                $reader.GetString(2) -cne $fileInfo.Digest) {
                throw "History mismatch at version $($applied + 1). Restore the original migration."
            }
            $applied++
        }
    } finally { $reader.Dispose() }
    if ($CheckJournal) {
        if ($applied -ne $scripts.Count) { throw 'Journal is missing one or more versions.' }
        Write-Output "$Database verified $applied versions, filenames and SHA-256 hashes against local files (read-only)."
        return
    }
    if ($VerifyReplay -and $applied -ne $scripts.Count) { throw 'Apply pending migrations before replay.' }
    if ($VerifyReplay) {
        $command.CommandText = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'runner/Snapshot.sql'), $utf8)
        [void]$command.ExecuteNonQuery()
    }

    $record = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'runner/Record.sql'), $utf8)
    foreach ($scriptInfo in $scripts) {
        if (!$VerifyReplay -and $scriptInfo.Number -le $applied) {
            Write-Output "SKIP $($scriptInfo.Name)"
            continue
        }
        $command.Parameters.Clear()
        $batch = 0
        foreach ($statement in $scriptInfo.Batches) {
            $batch++
            $stage = "$($scriptInfo.Name) batch $batch"
            $command.CommandText = $statement
            [void]$command.ExecuteNonQuery()
        }
        if (!$VerifyReplay) {
            $stage = "$($scriptInfo.Name) journal"
            $command.CommandText = $record
            $command.Parameters.Add('@VersionNumber', [Data.SqlDbType]::Int).Value = $scriptInfo.Number
            $command.Parameters.Add('@FileName', [Data.SqlDbType]::NVarChar, 260).Value = $scriptInfo.Name
            $command.Parameters.Add('@Sha256', [Data.SqlDbType]::Char, 64).Value = $scriptInfo.Digest
            [void]$command.ExecuteNonQuery()
        }
        Write-Output "EXECUTED $($scriptInfo.Name) ($batch batches)"
    }
    if ($VerifyReplay) {
        $stage = 'replay comparison'
        $command.CommandText = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'runner/CheckReplay.sql'), $utf8)
        [void]$command.ExecuteNonQuery()
    }
    if ($DryRun -or $VerifyReplay) {
        $transaction.Rollback()
        Write-Output 'Verification succeeded. Transaction rolled back.'
    } else {
        $transaction.Commit()
        Write-Output "Committed $($scripts.Count - $applied) migration(s) to $Database."
    }
} catch {
    if ($null -ne $transaction -and $null -ne $transaction.Connection) { $transaction.Rollback() }
    if ($Azure) { throw "Migration failed at $stage. Review the database privately." }
    throw "Migration failed at $stage. $($_.Exception.Message)"
} finally {
    $command.Dispose()
    if ($null -ne $transaction) { $transaction.Dispose() }
    $connection.Dispose()
}
