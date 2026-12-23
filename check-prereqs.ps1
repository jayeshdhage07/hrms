# HRMS prerequisite check (Windows). Read-only: installs nothing.
# Run:  powershell -ExecutionPolicy Bypass -File .\check-prereqs.ps1
$results = New-Object System.Collections.ArrayList

function Add-Result($Tool, $Ok, $Found, $Required, $Fix) {
    $status = if ($Ok) { 'OK' } elseif ($Required) { 'MISSING' } else { 'OPTIONAL' }
    [void]$results.Add([pscustomobject]@{ Tool = $Tool; Status = $status; Found = $Found; Fix = $(if ($Ok) { '' } else { $Fix }) })
}
function Get-Out($Command, $Arguments) {
    if (-not (Get-Command $Command -ErrorAction SilentlyContinue)) { return $null }
    try { return (& $Command @Arguments 2>$null | Out-String).Trim() } catch { return $null }
}

# Node.js: Angular 22 needs ^22.22.3, ^24.15.0 or ^26.0.0
$node = Get-Out 'node' @('--version')
$nodeOk = $false
if ($node -match '^v(\d+\.\d+\.\d+)') {
    $v = [version]$Matches[1]
    $nodeOk = ($v.Major -eq 22 -and $v -ge [version]'22.22.3') -or
              ($v.Major -eq 24 -and $v -ge [version]'24.15.0') -or ($v.Major -eq 26)
}
Add-Result 'Node.js' $nodeOk $node $true 'winget install OpenJS.NodeJS.LTS'

$npm = Get-Out 'npm' @('--version')
Add-Result 'npm' ([bool]$npm) $npm $true 'Comes with Node.js'

$git = Get-Out 'git' @('--version')
Add-Result 'Git' ([bool]$git) $git $true 'winget install Git.Git'

$sdks = Get-Out 'dotnet' @('--list-sdks')
$sdk10 = @($sdks -split "`r?`n" | Where-Object { $_ -match '^10\.' })
Add-Result '.NET 10 SDK' ($sdk10.Count -gt 0) (($sdk10 -join '; ') -replace ' \[.*?\]', '') $true 'winget install Microsoft.DotNet.SDK.10'

# SQL Server engine (SSMS alone is only a client)
$svc = @(Get-Service -Name 'MSSQLSERVER', 'MSSQL$*' -ErrorAction SilentlyContinue)
$found = ($svc | ForEach-Object { "$($_.Name)=$($_.Status)" }) -join '; '
$running = @($svc | Where-Object { $_.Status -eq 'Running' }).Count -gt 0
Add-Result 'SQL Server engine' $running $found $true 'Install SQL Server 2025 Developer or Express, or start the service'

$ssmsPaths = @("$env:ProgramFiles\Microsoft SQL Server Management Studio*", "${env:ProgramFiles(x86)}\Microsoft SQL Server Management Studio*")
$ssms = @(Get-Item -Path $ssmsPaths -ErrorAction SilentlyContinue)
Add-Result 'SSMS' ($ssms.Count -gt 0) (($ssms | ForEach-Object { $_.Name }) -join '; ') $false 'winget search SSMS'

$sqlcmd = Get-Command sqlcmd -ErrorAction SilentlyContinue
Add-Result 'sqlcmd' ([bool]$sqlcmd) $(if ($sqlcmd) { $sqlcmd.Source }) $false 'winget install Microsoft.Sqlcmd'

$code = Get-Out 'code' @('--version')
Add-Result 'VS Code' ([bool]$code) $(if ($code) { ($code -split "`r?`n")[0] }) $true 'winget install Microsoft.VisualStudioCode'

$ext = Get-Out 'code' @('--list-extensions')
foreach ($e in @(
        @('openai.chatgpt', 'Codex extension', $true),
        @('ms-dotnettools.csdevkit', 'C# Dev Kit', $true),
        @('angular.ng-template', 'Angular Language Service', $false),
        @('ms-mssql.mssql', 'SQL Server (mssql)', $false))) {
    $has = [bool]($ext -split "`r?`n" | Where-Object { $_ -ieq $e[0] })
    Add-Result $e[1] $has $(if ($has) { 'installed' }) $e[2] "code --install-extension $($e[0])"
}

# Visual Studio 2026 (version 18) is needed to target .NET 10 in the IDE; optional for now
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = $null
if (Test-Path $vswhere) { $vs = (& $vswhere -products * -version '[18.0,)' -property displayName | Out-String).Trim() }
Add-Result 'Visual Studio 2026' ([bool]$vs) $vs $false 'Install Community with ASP.NET workload (needed later)'

$azJson = Get-Out 'az' @('version', '-o', 'json')
$az = if ($azJson) { ($azJson | ConvertFrom-Json).'azure-cli' }
Add-Result 'Azure CLI' ([bool]$az) $az $false 'winget install Microsoft.AzureCLI (needed for deployment)'

$results | Format-Table -AutoSize -Wrap | Out-String -Width 160 | Write-Host
$missing = @($results | Where-Object { $_.Status -eq 'MISSING' }).Count
if ($missing -gt 0) { Write-Host "$missing required item(s) missing."; exit 1 }
Write-Host 'All required items found.'
exit 0
