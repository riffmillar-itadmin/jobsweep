<#
.SYNOPSIS
    Builds the JobSweep module and tests it as an installed module.

.DESCRIPTION
    Builds the module with tools\Build-Module.ps1 into a temporary folder, then
    checks what goes in the package, imports it and runs every command: a first
    start with no profile, Initialize-JobSweep, whole sweeps against a fake
    employer, both finder commands, and the same scripts run as a clone. Where
    Publish-PSResource is available it also publishes to a temporary local folder
    and imports the package it gets back.

    No network. Your own profile and sweeps are never read or written: the module's
    folder is set to a temporary one for the run, and everything is removed after.

.EXAMPLE
    .\Test-JobSweepModule.ps1

.EXAMPLE
    .\Test-JobSweepModule.ps1 -BothEditions
    Runs the tests under Windows PowerShell 5.1 and PowerShell 7. Exits 1 if
    either fails or is not installed. Run this before every commit.
#>
[CmdletBinding()]
param(
    # Run these tests under powershell.exe AND pwsh, each in its own process.
    [switch] $BothEditions,
    # Where a run writes its counts as JSON. -BothEditions sets this; you never need to.
    [string] $ResultPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'JobSweep.Summary.ps1')

if ($BothEditions) {
    $results = foreach ($exe in 'powershell.exe', 'pwsh') {
        if ($exe -eq 'pwsh') { Write-Host '' }
        Write-Host "==== $exe ====" -ForegroundColor Cyan
        if (-not (Get-Command $exe -ErrorAction SilentlyContinue)) {
            Write-Host "$exe not found -- cannot test this edition." -ForegroundColor Red
            [pscustomobject][ordered]@{ Edition = $exe; Version = '-'; Module = '-'; Pass = '-'; Fail = '-'; Skipped = '-'; Result = 'MISSING' }
            continue
        }
        $out = Join-Path ([IO.Path]::GetTempPath()) ("jobsweep-module-{0}.json" -f ([guid]::NewGuid().ToString('N')))
        $ver = & $exe -NoProfile -Command '$PSVersionTable.PSVersion.ToString()'
        & $exe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath -ResultPath $out | Out-Host
        $code = $LASTEXITCODE
        $r = $null
        if (Test-Path -LiteralPath $out) {
            try { $r = Get-Content -Raw -LiteralPath $out | ConvertFrom-Json }
            catch { Write-Host "Could not read the $exe result file: $($_.Exception.Message)" -ForegroundColor Red }
            Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
        }
        [pscustomobject][ordered]@{
            Edition = $exe
            Version = "$ver"
            Module  = $(if ($r) { $r.Module } else { '-' })
            Pass    = $(if ($r) { $r.Pass } else { '-' })
            Fail    = $(if ($r) { $r.Fail } else { '-' })
            Skipped = $(if ($r) { $r.Skipped } else { '-' })
            Result  = $(if ($code -eq 0 -and $r) { 'PASS' } elseif ($code -eq 0) { 'FAIL (no counts written)' } else { "FAIL (exit $code)" })
        }
    }
    $results = @($results)
    $counted = @($results | Where-Object { "$($_.Pass)" -match '^\d+$' })
    $sumPass = 0; $sumFail = 0; $sumSkip = 0
    foreach ($r in $counted) { $sumPass += [int]$r.Pass; $sumFail += [int]$r.Fail; $sumSkip += [int]$r.Skipped }
    $bad = @($results | Where-Object { $_.Result -ne 'PASS' }).Count
    if ($bad -gt 0 -and $sumFail -eq 0) { $sumFail = $bad }
    Write-JobSweepSummary -Script 'Test-JobSweepModule.ps1 -BothEditions' -Target $PSScriptRoot `
        -Rows $results -Pass $sumPass -Fail $sumFail -Skip $sumSkip
    if ($bad -gt 0) { exit 1 }
    exit 0
}

$pass = 0; $fail = 0; $skipped = 0; $note = ''; $version = '-'
function Check {
    param([string]$What, $Got, $Want)
    if ("$Got" -eq "$Want") { $script:pass++ }
    else { $script:fail++; Write-Host ("  FAIL  {0}`n        got  '{1}'`n        want '{2}'" -f $What, $Got, $Want) -ForegroundColor Red }
}
function Get-FileList {
    # Cut at the folder's own name rather than by length: a temp path can come
    # back in its short form (RUNNER~1) or its long one.
    param([string]$Folder)
    $cut = '^.*?[\\/]' + [regex]::Escape((Split-Path (Split-Path $Folder -Parent) -Leaf)) + '[\\/]' + [regex]::Escape((Split-Path $Folder -Leaf)) + '[\\/]'
    (@(Get-ChildItem -LiteralPath $Folder -Recurse -File | ForEach-Object { $_.FullName -replace $cut, '' -replace '\\', '/' }) | Sort-Object) -join ', '
}

$work = Join-Path ([IO.Path]::GetTempPath()) ('jobsweep-module-' + [guid]::NewGuid().ToString('N'))
$savedHome = $env:JOBSWEEP_HOME
$repoName = 'JobSweepTest' + [guid]::NewGuid().ToString('N')
$repoAdded = $false
$commands = 'Find-JobSweepEmployer', 'Find-JobSweepSource', 'Initialize-JobSweep', 'Invoke-JobSweep'
$scriptFor = @{ 'Find-JobSweepEmployer' = 'Find-JobSweepEmployers.ps1'; 'Find-JobSweepSource' = 'Find-JobSweepSources.ps1'
                'Initialize-JobSweep' = 'Initialize-JobSweep.ps1'; 'Invoke-JobSweep' = 'Invoke-JobSweep.ps1' }
try {
    $null = New-Item -ItemType Directory -Path $work -Force
    $work = (Get-Item -LiteralPath $work).FullName

    Write-Host '-- BUILD: what goes in the package --'
    & (Join-Path (Join-Path $PSScriptRoot 'tools') 'Build-Module.ps1') -OutputPath $work *> $null
    $modRoot = Join-Path $work 'JobSweep'
    $manifestPath = Join-Path $modRoot 'JobSweep.psd1'
    $packed = Get-FileList $modRoot
    Check 'package: only these files' (@($packed -split ', ' | Sort-Object) -join ', ') (@(
        'docs/example-board.html', 'Find-JobSweepEmployers.ps1', 'Find-JobSweepSources.ps1', 'Initialize-JobSweep.ps1'
        'Invoke-JobSweep.ps1', 'JobSweep.local.example.psd1', 'JobSweep.psd1', 'JobSweep.psm1', 'JobSweep.Summary.ps1'
        'JobSweep.targeting.example.psd1', 'JobSweep.targeting.psd1', 'LICENSE', 'prompts/build-tracking-board.md' | Sort-Object) -join ', ')
    $manifest = Test-ModuleManifest -Path $manifestPath
    $version = "$($manifest.Version)"
    $declared = [regex]::Match([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Invoke-JobSweep.ps1')), "(?m)^\`$JobSweepVersion = '([\d.]+)'").Groups[1].Value
    Check 'manifest: the collector''s version' $version $declared
    Check 'manifest: release notes for this version' ($manifest.ReleaseNotes -like "$($declared): *") 'True'

    Import-Module $manifestPath -Force
    Check 'module: these commands and no others' (@(Get-Command -Module JobSweep | ForEach-Object Name | Sort-Object) -join ', ') ($commands -join ', ')
    foreach ($c in $commands) {
        $want = @((Get-Command (Join-Path $modRoot $scriptFor[$c])).Parameters.Keys | Sort-Object) -join ', '
        Check "${c}: the script's parameters" (@((Get-Command $c).Parameters.Keys | Sort-Object) -join ', ') $want
        $help = Get-Help $c -Full | Out-String -Width 200
        Check "${c}: help names commands, not scripts" (($help -match 'SYNOPSIS') -and ($help -notmatch '(Invoke-JobSweep|Initialize-JobSweep|Find-JobSweep\w+)\.ps1')) 'True'
    }

    Write-Host '-- FOLDER: where the module keeps your files --'
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $modRoot 'Invoke-JobSweep.ps1'), [ref]$null, [ref]$null)
    foreach ($f in @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in @('Get-JobSweepHome', 'Get-JobSweepProfilePath') }, $true))) {
        . ([scriptblock]::Create($f.Extent.Text))
    }
    $env:JOBSWEEP_HOME = $null
    $documents = [Environment]::GetFolderPath('MyDocuments')
    if ($documents) { Check 'folder: Documents\JobSweep' (Get-JobSweepHome $modRoot) (Join-Path $documents 'JobSweep') }
    else { $skipped++; Write-Host '  SKIP  this account has no Documents folder' -ForegroundColor DarkYellow }
    Check 'folder: a clone uses its own' (Get-JobSweepHome $PSScriptRoot) $PSScriptRoot
    $env:JOBSWEEP_HOME = 'jobs'
    $err = try { Get-JobSweepHome $modRoot } catch { $_.Exception.Message }
    Check 'folder: JOBSWEEP_HOME must be a full path' $err "JOBSWEEP_HOME must be a full path, not 'jobs'."
    $sweepHome = Join-Path $work 'home'
    $env:JOBSWEEP_HOME = $sweepHome
    Check 'folder: JOBSWEEP_HOME wins' (Get-JobSweepHome $modRoot) $sweepHome

    Write-Host '-- FIRST START: no profile, then Initialize-JobSweep --'
    $text = Invoke-JobSweep *>&1 | Out-String -Width 400
    Check 'no profile: exit code 2, and the session goes on' $LASTEXITCODE 2
    Check 'no profile: says what to run' ($text -like '*There is no profile yet*Run Initialize-JobSweep*') 'True'
    # The same in a window of its own, the way a scheduled task runs it.
    $exe = (Get-Process -Id $PID).Path
    $text = & $exe -NoProfile -ExecutionPolicy Bypass -Command "Import-Module '$manifestPath'; Invoke-JobSweep *> `$null; 'still open'; exit `$LASTEXITCODE"
    Check 'own process: the window stays, the exit code comes through' "$text|$LASTEXITCODE" 'still open|2'

    Initialize-JobSweep *> $null
    Check 'Initialize: creates the profile and the prompt' (Get-FileList $sweepHome) 'build-tracking-board.local.md, JobSweep.local.psd1'
    $localProfile = Join-Path $sweepHome 'JobSweep.local.psd1'
    # No LocationExclude, CommuteExclude or RemoteBlock: leaving them out used to stop the run partway.
    "@{ LocationInclude = @('Harborview'); Sources = @(@{ Provider='Workday'; Company='Example Clinic'; WdHost='https://clinic.wd1.myworkdayjobs.com'; Tenant='clinic'; Site='Jobs'; ThrottleMs=1 }) }" | Set-Content -LiteralPath $localProfile
    $mine = Get-Content -Raw -LiteralPath $localProfile
    Initialize-JobSweep *> $null
    Check 'Initialize: never changes a file that is there' (Get-Content -Raw -LiteralPath $localProfile) $mine

    Write-Host '-- SWEEPS: a fake employer, no network --'
    $fake = @{ Ids = @('X-1'); Down = $false }
    Set-Item Function:\global:Invoke-WebRequest -Value ({
        param($Uri, $Method, $UserAgent, $Body, $ContentType, $TimeoutSec, $OperationTimeoutSeconds, $Headers, $WebSession, [switch]$UseBasicParsing)
        $null = $Method, $UserAgent, $ContentType, $TimeoutSec, $OperationTimeoutSeconds, $Headers, $WebSession, $UseBasicParsing
        if ($fake.Down) { throw 'Response status code does not indicate success: 404 (Not Found).' }
        $json = if ([string]$Uri -match '/jobs$') {
            $rows = if ([int]($Body | ConvertFrom-Json).offset -eq 0) {
                foreach ($i in $fake.Ids) { [pscustomobject]@{ title = 'Systems Administrator'; externalPath = "/job/Harborview/Systems-Administrator_$i"; locationsText = 'Harborview, WM'; postedOn = 'Posted Today'; bulletFields = @($i) } }
            }
            ConvertTo-Json -Depth 5 -Compress -InputObject ([pscustomobject]@{ total = @($fake.Ids).Count; jobPostings = @($rows) })
        } else {
            '{ "jobPostingInfo": { "title": "Systems Administrator", "location": "Harborview, WM", "jobDescription": "<p>Look after our servers.</p>", "startDate": "2026-01-15" } }'
        }
        [pscustomobject]@{ RawContentStream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($json)) }
    }.GetNewClosure())
    $sweeps = Join-Path $sweepHome 'Sweeps'
    $found = {
        $csv = @(Get-ChildItem -LiteralPath $sweeps -Filter 'sweep-*-candidates.csv')
        if ($csv.Count) { (@(Import-Csv -LiteralPath $csv[0].FullName) | ForEach-Object { "$($_.Company) $($_.ReqId)" }) -join ', ' } else { 'nothing new' }
        Get-ChildItem -LiteralPath $sweeps -Filter 'sweep-*' -File | Remove-Item
    }
    $null = Invoke-JobSweep *>&1
    Check 'sweep: a clean run exits 0' $LASTEXITCODE 0
    Check 'sweep: finds the posting, in the module''s folder' (& $found) 'Example Clinic X-1'
    $null = Invoke-JobSweep *>&1
    Check 'sweep: remembers it' (& $found) 'nothing new'
    $fake.Ids = @('X-1', 'X-2')
    $null = Invoke-JobSweep -DryRun *>&1
    Check 'sweep: parameters pass through' ('{0}|{1}' -f (& $found), ((Get-Content -Raw -LiteralPath (Join-Path $sweeps '_seen.json')) -like '*X-2*')) 'Example Clinic X-2|False'
    $fake.Down = $true
    $null = Invoke-JobSweep *>&1
    Check 'sweep: an employer that fails exits 1' $LASTEXITCODE 1
    $fake.Down = $false

    Initialize-JobSweep -IncludeTitleRules *> $null
    $titles = Join-Path $sweepHome 'JobSweep.targeting.psd1'
    Check 'title rules: copied when asked' (Test-Path -LiteralPath $titles) 'True'
    "@{ TitleInclude = @('baker'); TitleExclude = @('night') }" | Set-Content -LiteralPath $titles
    $null = Invoke-JobSweep *>&1
    Check 'title rules: your copy wins' (& $found) 'nothing new'

    Write-Host '-- FINDERS --'
    $json = Join-Path $work 'scout.json'
    Find-JobSweepSource -NoProbe -OutFile $json -Url 'https://clinic.wd1.myworkdayjobs.com/Jobs', 'https://jobs.lever.co/example-fintech' *> $null
    Check 'Find-JobSweepSource: reads your profile' (@(Get-Content -Raw -LiteralPath $json | ConvertFrom-Json | ForEach-Object { $_ } | ForEach-Object Status) -join ', ') 'already in profile, new (not probed)'
    Find-JobSweepEmployer -Dataset Local *> $null
    Check 'Find-JobSweepEmployer: writes to the module''s folder' @(Get-ChildItem -LiteralPath $sweeps -Filter 'employers-*.csv').Count 1
    Check 'module folder: nothing written to it' (Get-FileList $modRoot) $packed

    Write-Host '-- CLONE: the same scripts without the module --'
    $clone = Join-Path $work 'clone'
    $null = New-Item -ItemType Directory -Path $clone
    foreach ($n in 'Invoke-JobSweep.ps1', 'JobSweep.targeting.psd1') { Copy-Item -LiteralPath (Join-Path $PSScriptRoot $n) -Destination $clone }
    Copy-Item -LiteralPath $localProfile -Destination $clone
    $sweeps = Join-Path $clone 'Sweeps'
    $null = & (Join-Path $clone 'Invoke-JobSweep.ps1') *>&1
    Check 'clone: profile and sweeps beside the scripts' ('{0}|{1}' -f $LASTEXITCODE, (& $found)) '0|Example Clinic X-1, Example Clinic X-2'

    Write-Host '-- PUBLISH: to a local folder and back --'
    if (Get-Command Publish-PSResource -ErrorAction SilentlyContinue) {
        $feed = Join-Path $work 'feed'; $saved = Join-Path $work 'saved'
        $null = New-Item -ItemType Directory -Path $feed, $saved
        Register-PSResourceRepository -Name $repoName -Uri $feed -Trusted
        $repoAdded = $true
        Publish-PSResource -Path $manifestPath -Repository $repoName
        Check 'publish: one package' (@(Get-ChildItem -LiteralPath $feed -Filter '*.nupkg').Name -join ', ') "JobSweep.$version.nupkg"
        Save-PSResource -Name JobSweep -Repository $repoName -Path $saved -TrustRepository
        $back = Join-Path (Join-Path $saved 'JobSweep') $version
        Remove-Module JobSweep
        Import-Module (Join-Path $back 'JobSweep.psd1') -Force
        Check 'publish: the package imports' (@(Get-Command -Module JobSweep | ForEach-Object Name | Sort-Object) -join ', ') ($commands -join ', ')
        Check 'publish: every file came back' @(($packed -split ', ') | Where-Object { -not (Test-Path -LiteralPath (Join-Path $back $_)) }).Count 0
    } else { $skipped++; Write-Host '  SKIP  Publish-PSResource is not installed for this edition' -ForegroundColor DarkYellow }
} catch {
    $fail++
    $note = "stopped at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)"
    Write-Host "  FAIL  $note" -ForegroundColor Red
} finally {
    if ($repoAdded) { Unregister-PSResourceRepository -Name $repoName }
    $env:JOBSWEEP_HOME = $savedHome
    if (Test-Path Function:\Invoke-WebRequest) { Remove-Item Function:\Invoke-WebRequest }
    Remove-Module JobSweep -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}

if ($ResultPath) {
    Write-Host "`nPASS $pass   FAIL $fail   SKIPPED $skipped"
    [ordered]@{ Pass = $pass; Fail = $fail; Skipped = $skipped; Module = $version } |
        ConvertTo-Json -Compress | Set-Content -LiteralPath $ResultPath -Encoding utf8
} else {
    $row = [pscustomobject][ordered]@{
        Edition = $PSVersionTable.PSEdition; Version = "$($PSVersionTable.PSVersion)"; Module = $version
        Pass = $pass; Fail = $fail; Skipped = $skipped; Result = $(if ($fail -gt 0) { 'FAIL' } else { 'PASS' }) }
    if ($note) { $row | Add-Member -NotePropertyName Note -NotePropertyValue $note }
    Write-JobSweepSummary -Script 'Test-JobSweepModule.ps1' -Target $PSScriptRoot -Rows @($row) -Pass $pass -Fail $fail -Skip $skipped
}
if ($fail -gt 0) { exit 1 }
