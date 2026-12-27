<#
.SYNOPSIS
    Builds the JobSweep module, the form JobSweep takes on the PowerShell Gallery.

.DESCRIPTION
    Copies the scripts, the example profile, the title rules, the board prompt, the
    example board and the licence into -OutputPath\JobSweep, and writes a manifest
    and a root module beside them. Only the files listed in Get-ModuleFile go in,
    so a private profile beside the scripts can't end up in the package.

    The root module has one command per script, Initialize-JobSweep, Invoke-JobSweep,
    Find-JobSweepSource and Find-JobSweepEmployer, each with the script's own
    parameters and help, generated from the script, so the two can't drift. Each
    command runs the script beside it and leaves the script's exit code in
    $LASTEXITCODE.

    The manifest takes its version from $JobSweepVersion in the collector, the author
    from the copyright line in LICENSE, and the release notes from that version's
    entry in the README changelog. A build stops if any of them is missing.

    The scripts run from the repository exactly as before; the module is only
    another way to install them.

    To publish, give Publish-PSResource the manifest file, not the module folder.
    Given a folder, it can read another .psd1 there as the manifest.

.PARAMETER OutputPath
    The folder to build in. The module goes in a JobSweep folder inside it,
    replacing an earlier build. Defaults to out under the repository, which git
    ignores.

.EXAMPLE
    .\tools\Build-Module.ps1
    Publish-PSResource -Path .\out\JobSweep\JobSweep.psd1 -Repository PSGallery -ApiKey $key
    Build, then publish to the PowerShell Gallery.

.NOTES
    Part of JobSweep. Windows PowerShell 5.1 or PowerShell 7, on any operating system.
#>

[CmdletBinding()]
param(
    [string]$OutputPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ModuleName = 'JobSweep'
# The Gallery knows the module by this GUID. Never change it.
$ModuleGuid = 'de818857-5167-4c2a-bf13-becee460d5bd'
$ProjectUri = 'https://github.com/riffmillar-itadmin/jobsweep'

# Command name to script name. Command nouns are singular; the scripts keep the
# names they have always had.
$Commands = [ordered]@{
    'Initialize-JobSweep'   = 'Initialize-JobSweep.ps1'
    'Invoke-JobSweep'       = 'Invoke-JobSweep.ps1'
    'Find-JobSweepSource'   = 'Find-JobSweepSources.ps1'
    'Find-JobSweepEmployer' = 'Find-JobSweepEmployers.ps1'
}

function Get-ModuleVersion {
    # $JobSweepVersion, read from the collector's text rather than run.
    param([string]$SweepScript)
    $m = [regex]::Match([IO.File]::ReadAllText($SweepScript), "(?m)^\`$JobSweepVersion = '(\d+\.\d+\.\d+)'")
    if (-not $m.Success) { throw "Can't find `$JobSweepVersion in $SweepScript." }
    $m.Groups[1].Value
}

function Get-CopyrightHolder {
    # The name on LICENSE's copyright line, such as 'Copyright 2026 A. Name'.
    param([string]$LicensePath)
    $m = [regex]::Match([IO.File]::ReadAllText($LicensePath), '(?m)^\s*Copyright (\d{4}) (\S.*?)\s*$')
    if (-not $m.Success) { throw "Can't find a copyright line in $LicensePath." }
    [pscustomobject]@{ Year = $m.Groups[1].Value; Name = $m.Groups[2].Value }
}

function Get-ReleaseNote {
    # This version's entry in the README changelog, as plain text.
    param([string]$ReadmePath, [string]$Version)
    $found = $false
    $lines = foreach ($line in [IO.File]::ReadAllLines($ReadmePath)) {
        if ($line -match ('^- \*\*' + [regex]::Escape($Version) + '\*\* \(\d{4}-\d{2}-\d{2}\): (.+)$')) { $found = $true; $Matches[1]; continue }
        if (-not $found) { continue }
        if ($line -notmatch '^\s+\S') { break }
        $line.Substring(2)
    }
    if (-not $found) { throw "The README changelog has no entry for $Version." }
    (($lines -join "`n") -replace '`', '' -replace '\[([^\]]+)\]\([^)]+\)', '$1')
}

function ConvertTo-ModuleFunction {
    # A function that runs one script, with that script's help, attributes and
    # parameters. Script names in the help become command names.
    param([string]$ScriptPath, [string]$Name)
    $tokens = $null
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($ScriptPath, [ref]$tokens, [ref]$errors)
    if (@($errors).Count -gt 0) { throw "$ScriptPath doesn't parse: $($errors[0].Message)" }
    $help = @($tokens | Where-Object { $_.Kind -eq 'Comment' -and $_.Text.StartsWith('<#') })
    if ($help.Count -eq 0) { throw "$ScriptPath has no comment-based help." }
    $helpText = $help[0].Text
    foreach ($c in $Commands.Keys) { $helpText = $helpText -replace ('(?:\.\\)?\b' + [regex]::Escape($Commands[$c])), $c }
    $block = $ast.ParamBlock
    if (-not $block) { throw "$ScriptPath has no param block." }
    $text = $ast.Extent.Text
    $start = $block.Extent.StartOffset
    foreach ($a in @($block.Attributes)) { $start = [math]::Min($start, $a.Extent.StartOffset) }
    $paramText = $text.Substring($start - $ast.Extent.StartOffset, $block.Extent.EndOffset - $start)
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add("function $Name {")
    $lines.Add($helpText)
    $lines.Add($paramText)
    $lines.Add('')
    $lines.Add("    & (Join-Path `$PSScriptRoot '$(Split-Path $ScriptPath -Leaf)') @PSBoundParameters")
    $lines.Add('}')
    $lines -join "`n"
}

function Get-ModuleFile {
    # The repository files that go in the module, as Source and the path in it.
    param([string]$Root)
    $files = [Collections.Generic.List[object]]::new()
    foreach ($name in @($Commands.Values) + @(
            'JobSweep.Summary.ps1', 'JobSweep.targeting.psd1', 'JobSweep.targeting.example.psd1', 'JobSweep.local.example.psd1'
            'prompts/build-tracking-board.md', 'docs/example-board.html', 'LICENSE')) {
        $files.Add([pscustomobject]@{ Source = Join-Path $Root $name; Target = $name })
    }
    foreach ($f in $files) {
        if (-not (Test-Path -LiteralPath $f.Source -PathType Leaf)) { throw "Can't find $($f.Source)." }
    }
    $files.ToArray()
}

# Dot-sourced (as the tests do): define the functions above and stop here.
if ($MyInvocation.InvocationName -eq '.') { return }

$root = Split-Path $PSScriptRoot -Parent
if (-not $OutputPath) { $OutputPath = Join-Path $root 'out' }
$OutputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
$moduleRoot = Join-Path $OutputPath $ModuleName

$version = Get-ModuleVersion (Join-Path $root 'Invoke-JobSweep.ps1')
$holder = Get-CopyrightHolder (Join-Path $root 'LICENSE')
$notes = Get-ReleaseNote -ReadmePath (Join-Path $root 'README.md') -Version $version
$files = @(Get-ModuleFile $root)

# An earlier build is replaced, but only a folder that holds this module, so a
# wrong -OutputPath can't remove anything else.
if (Test-Path -LiteralPath $moduleRoot) {
    if (-not (Test-Path -LiteralPath (Join-Path $moduleRoot "$ModuleName.psd1"))) {
        throw "$moduleRoot exists and doesn't hold an earlier build of $ModuleName, so it isn't replaced."
    }
    Remove-Item -LiteralPath $moduleRoot -Recurse -Force
}
$null = New-Item -ItemType Directory -Path $moduleRoot -Force
foreach ($f in $files) {
    $target = Join-Path $moduleRoot $f.Target
    $null = New-Item -ItemType Directory -Path (Split-Path $target -Parent) -Force
    Copy-Item -LiteralPath $f.Source -Destination $target
}

# With a BOM, so Windows PowerShell 5.1 reads any non-ASCII text as UTF-8.
$utf8 = [Text.UTF8Encoding]::new($true)
$module = [Collections.Generic.List[string]]::new()
$module.Add("# $ModuleName $version, built by tools/Build-Module.ps1 from the scripts")
$module.Add('# beside this file. Each command runs its script; change the scripts, not this.')
$module.Add('')
foreach ($name in $Commands.Keys) {
    $module.Add((ConvertTo-ModuleFunction -ScriptPath (Join-Path $root $Commands[$name]) -Name $name))
    $module.Add('')
}
$module.Add("Export-ModuleMember -Function $(@($Commands.Keys) -join ', ')")
[IO.File]::WriteAllText((Join-Path $moduleRoot "$ModuleName.psm1"), (($module -join "`n") + "`n"), $utf8)

$manifest = @{
    Path                 = Join-Path $moduleRoot "$ModuleName.psd1"
    RootModule           = "$ModuleName.psm1"
    ModuleVersion        = $version
    Guid                 = $ModuleGuid
    Author               = $holder.Name
    CompanyName          = $holder.Name
    Copyright            = "Copyright $($holder.Year) $($holder.Name). Apache License 2.0."
    Description          = 'Reads the public job boards employers run themselves (Greenhouse, Lever, Workday, iCIMS, Ashby, SmartRecruiters, Oracle, Taleo and more), screens the postings against your own title, location, pay, degree, clearance and travel rules, and reports only the ones you have not seen before. Also finds employers near you and the job boards they use. Start with Initialize-JobSweep.'
    PowerShellVersion    = '5.1'
    CompatiblePSEditions = @('Desktop', 'Core')
    FunctionsToExport    = @($Commands.Keys)
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()
    Tags                 = @('Jobs', 'JobSearch', 'Careers', 'ATS', 'Greenhouse', 'Lever', 'Workday', 'iCIMS', 'Ashby', 'Windows', 'PSEdition_Desktop', 'PSEdition_Core')
    ProjectUri           = $ProjectUri
    LicenseUri           = "$ProjectUri/blob/main/LICENSE"
    ReleaseNotes         = "$version`: $notes`n`nFull changelog: $ProjectUri#changelog"
}
New-ModuleManifest @manifest
# New-ModuleManifest writes UTF-16 on Windows PowerShell 5.1, and leaves
# trailing spaces; keep one encoding and no trailing spaces.
$text = [IO.File]::ReadAllText($manifest.Path) -replace '[ \t]+(\r?\n)', '$1'
# PowerShell 7 comments out an empty export list, which then means everything.
# State each one, so the module exports its four functions and nothing more.
foreach ($key in 'CmdletsToExport', 'VariablesToExport', 'AliasesToExport') {
    $text = $text -replace "(?m)^#?[ \t]*$key = [^\r\n]*", "$key = @()"
}
[IO.File]::WriteAllText($manifest.Path, $text, $utf8)

Write-Host "Built $ModuleName $version in $moduleRoot" -ForegroundColor Cyan
Write-Host "To publish: Publish-PSResource -Path '$($manifest.Path)' -Repository PSGallery -ApiKey <key>"
Get-Item -LiteralPath $moduleRoot
