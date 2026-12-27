<#
.SYNOPSIS
    Sets up JobSweep for a first run: creates your profile, ready to fill in.

.DESCRIPTION
    Creates the folder JobSweep keeps your files in, and copies the starting
    files into it:

        JobSweep.local.psd1              your places, limits and employer list,
                                         from the shipped example
        build-tracking-board.local.md    the prompt that builds a tracking board
        JobSweep.targeting.psd1          the title rules, only with
                                         -IncludeTitleRules

    Installed as a module, the folder is Documents\JobSweep, or the one named in
    the JOBSWEEP_HOME environment variable. In a clone or a download it is the
    scripts' own folder.

    A file that is already there is never changed, so it is safe to run again.

.PARAMETER IncludeTitleRules
    Also copy the title rules, so you can edit them. The shipped rules look for IT
    operations, endpoint and identity jobs. Without your own copy, JobSweep uses
    the shipped rules and picks up improvements with each update. With one, it uses yours.

.EXAMPLE
    .\Initialize-JobSweep.ps1

.EXAMPLE
    .\Initialize-JobSweep.ps1 -IncludeTitleRules
    For a search outside IT operations.

.NOTES
    Part of JobSweep. Windows PowerShell 5.1 or PowerShell 7. Makes no network calls.
#>
[CmdletBinding()]
param(
    [switch] $IncludeTitleRules
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The folder rule comes from the collector, so both always agree on it.
$sweepScript = Join-Path $PSScriptRoot 'Invoke-JobSweep.ps1'
if (-not (Test-Path -LiteralPath $sweepScript)) { throw "Sweep script not found: $sweepScript" }
$ast = [System.Management.Automation.Language.Parser]::ParseFile($sweepScript, [ref]$null, [ref]$null)
$fn = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
                       $n.Name -eq 'Get-JobSweepHome' }, $true))
if ($fn.Count -ne 1) { throw "Could not read Get-JobSweepHome from $sweepScript" }
. ([scriptblock]::Create($fn[0].Extent.Text))
$sweepHome = Get-JobSweepHome $PSScriptRoot

$files = @(
    @{ From = 'JobSweep.local.example.psd1'; To = 'JobSweep.local.psd1' }
    @{ From = Join-Path 'prompts' 'build-tracking-board.md'; To = 'build-tracking-board.local.md' }
)
if ($IncludeTitleRules) { $files += @{ From = 'JobSweep.targeting.psd1'; To = 'JobSweep.targeting.psd1' } }

if (-not (Test-Path -LiteralPath $sweepHome -PathType Container)) { $null = New-Item -ItemType Directory -Path $sweepHome -Force }
$rows = foreach ($f in $files) {
    $to = Join-Path $sweepHome $f.To
    $result = 'already there, not changed'
    if (-not (Test-Path -LiteralPath $to)) {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $f.From) -Destination $to
        $result = 'created'
    }
    [pscustomobject]@{ File = $f.To; Result = $result }
}

Write-Host "`nJobSweep folder: $sweepHome" -ForegroundColor Cyan
Write-Host (($rows | Format-Table -AutoSize | Out-String -Width 200).TrimEnd())
Write-Host "`nNext:" -ForegroundColor Cyan
Write-Host "  1. Fill in $(Join-Path $sweepHome 'JobSweep.local.psd1'). Replace every example place and employer."
Write-Host '  2. Try one provider without saving anything: Invoke-JobSweep -Source Greenhouse -DryRun'
Write-Host '  3. Run the full sweep: Invoke-JobSweep'
Write-Host ''
