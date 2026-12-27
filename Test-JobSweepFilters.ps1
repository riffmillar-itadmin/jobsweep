<#
.SYNOPSIS
    Regression tests for Invoke-JobSweep.ps1's screening filters.

.DESCRIPTION
    Every silent-screening bug this toolset has had looked like "nothing was
    posted this week": \bmanager\b killing Software Asset Manager, a bare 'entra'
    matching CENTRAl Kitchen, a namesake city passing on a bare state name, a degree flag
    dropping a licensing req on a degree flag. None of them threw an error. A green
    exit code says the plumbing worked, not that the filter is right.

    This script pulls the $Config block and the pure Test-*/Get-* functions out of
    Invoke-JobSweep.ps1 using the PowerShell AST -- so it tests the real filter, not
    a copy that can drift -- and asserts on the cases that have actually bitten,
    plus the titles the profile most wants to survive.

    No network, no state, no output files. Run it after ANY change to the title,
    location or remote lists.

.EXAMPLE
    .\Test-JobSweepFilters.ps1

.EXAMPLE
    .\Test-JobSweepFilters.ps1 -BothEditions
    Runs the suite under Windows PowerShell 5.1 and PowerShell 7. Exits 1 if
    either fails or is not installed. Run this before every commit.
#>

[CmdletBinding()]
param(
    [string]   $SweepScript = "$PSScriptRoot\Invoke-JobSweep.ps1",
    # Profiles to merge onto the defaults before testing. Defaults to the pair
    # beside the sweep script -- point this at another profile to test it.
    [string[]] $ProfilePath,
    # Re-run this suite, with the same arguments, under powershell.exe AND pwsh.
    [switch]   $BothEditions,
    # Where a run writes its counts as JSON. -BothEditions sets this for each
    # edition so the summary table can show them; you never need to.
    [string]   $ResultPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The collector claims 5.1 and 7, and the two differ in ways that bite: web error
# shapes, default encodings, what -File does with an array argument. A green run
# on one edition says nothing about the other, so -BothEditions runs each in its
# own process and fails if either fails -- or is missing, since a skipped edition
# is exactly the silent pass this suite exists to prevent.
if ($BothEditions) {
    # -Command rather than -File: -File passes an array as one string, which
    # would break -ProfilePath.
    $q    = { param($s) "'" + ($s -replace "'", "''") + "'" }
    $call = "& $(& $q $PSCommandPath) -SweepScript $(& $q $SweepScript)"
    if ($ProfilePath) { $call += ' -ProfilePath ' + (($ProfilePath | ForEach-Object { & $q $_ }) -join ',') }

    # Each edition writes its counts and profile to its own temp file, so the
    # summary is one table that holds the whole result. A run that dies before
    # writing it shows '-' in those columns and fails on its exit code.
    $results = foreach ($exe in 'powershell.exe', 'pwsh') {
        # A blank line between the editions, but none before the first: the
        # summary printed before it, if any, already ends with one.
        if ($exe -eq 'pwsh') { Write-Host '' }
        Write-Host "==== $exe ====" -ForegroundColor Cyan
        if (-not (Get-Command $exe -ErrorAction SilentlyContinue)) {
            Write-Host "$exe not found -- cannot test this edition." -ForegroundColor Red
            [pscustomobject][ordered]@{ Edition = $exe; Version = '-'; Profile = '-'; Pass = '-'; Fail = '-'; Skipped = '-'; Result = 'MISSING' }
            continue
        }
        $out = Join-Path ([IO.Path]::GetTempPath()) ("jobsweep-result-{0}.json" -f ([guid]::NewGuid().ToString('N')))
        $ver = & $exe -NoProfile -Command '$PSVersionTable.PSVersion.ToString()'
        & $exe -NoProfile -ExecutionPolicy Bypass -Command ($call + ' -ResultPath ' + (& $q $out) + '; exit $LASTEXITCODE') | Out-Host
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
            Profile = $(if ($r) { $r.Profile } else { '-' })
            Pass    = $(if ($r) { $r.Pass } else { '-' })
            Fail    = $(if ($r) { $r.Fail } else { '-' })
            Skipped = $(if ($r) { $r.Skipped } else { '-' })
            Result  = $(if ($code -eq 0 -and $r) { 'PASS' } elseif ($code -eq 0) { 'FAIL (no counts written)' } else { "FAIL (exit $code)" })
        }
    }

    $results = @($results)
    $num = { param($v) if ("$v" -match '^\d+$') { [int]$v } else { 0 } }
    $sumPass = 0; $sumFail = 0; $sumSkip = 0
    foreach ($r in $results) { $sumPass += & $num $r.Pass; $sumFail += & $num $r.Fail; $sumSkip += & $num $r.Skipped }
    # An edition that is missing or died counts as a failure even with no FAIL rows.
    $bad = @($results | Where-Object { $_.Result -ne 'PASS' }).Count
    if ($bad -gt 0 -and $sumFail -eq 0) { $sumFail = $bad }
    . (Join-Path $PSScriptRoot 'JobSweep.Summary.ps1')
    Write-JobSweepSummary -Script 'Test-JobSweepFilters.ps1 -BothEditions' -Target $SweepScript `
        -Rows $results -Pass $sumPass -Fail $sumFail -Skip $sumSkip
    if ($bad -gt 0) { exit 1 }
    exit 0
}

if (-not (Test-Path -LiteralPath $SweepScript)) { throw "Sweep script not found: $SweepScript" }

# ---- extract the config and the pure functions, straight from the real script ----
$src = Get-Content -Raw -LiteralPath $SweepScript
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput($src, [ref]$null, [ref]$parseErrors)
if ($parseErrors) {
    $parseErrors | ForEach-Object { Write-Host "PARSE ERROR line $($_.Extent.StartLineNumber): $($_.Message)" -ForegroundColor Red }
    throw 'Sweep script does not parse. Fix that before testing filters.'
}

$want = @('Test-TitleMatch','Test-LocationMatch','Test-IsRemote','Test-IsRemoteTitle','Test-RemoteFlags',
          'Test-LicenceRequired','Get-DegreeFlag','Get-PayRange','Repair-TitleCase','Test-DeveloperRole',
          'Test-PhysicalDemand','Get-AnnualPayTop','Test-PayFloor','Test-TravelLimit','Test-IsRequisitionId','Test-LooksLikeLocationList','Resolve-WorkdayBullets',
          'Test-ComplianceTitleOnly','Test-ItContext','Test-PropertyAssetManager','Test-BrandLicensing','Test-ProviderLicensing','ConvertTo-AppliedUrl','Read-AppliedList','Test-AppliedPosting','Get-PostingScope','Get-PostingId','Get-PostingKey','Get-OldKey','Get-SeenKey','Test-SeenPosting','Get-DayforceJobs','Get-SharedNumber','Add-RepeatScreen','Add-SeenPosting','Get-SeenCount','Merge-JobSweepProfile',
          'ConvertFrom-DayforcePosting','Get-DayforcePay','Test-ClearanceRequired','Get-DegreeScreen',
          'Get-JsonValue','Get-WorkdayShortfall','ConvertFrom-RetryAfter','Get-RetryWait',
          'New-Posting','Convert-HtmlToText','Get-WorkdayJobs','Get-GreenhouseJobs','ConvertTo-LeverPlace','ConvertFrom-LeverJob','Get-LeverJobs',
          'Get-BoardPage','Get-JsonBlock','Get-LdPosting','Read-ListOrBoardPage','New-BoardPagePosting','Add-BoardPageDetail',
          'ConvertFrom-GreenhouseBoard','ConvertFrom-GreenhousePage','Read-GreenhouseBoard','Read-GreenhouseList',
          'ConvertFrom-LeverBoard','ConvertFrom-LeverPage','Read-LeverBoard','Read-LeverList',
          'ConvertFrom-AshbyBoard','ConvertFrom-AshbyPage','Read-AshbyBoard','Read-AshbyList',
          'ConvertFrom-RipplingListItem','Merge-RipplingRow','Get-RipplingPay','ConvertTo-IsoText',
          'Get-RipplingJobs','Add-RipplingDetail',
          'Get-PaylocityPageData','ConvertFrom-PaylocityJob','ConvertFrom-PaylocityDetail',
          'Get-PaylocityJobs','Add-PaylocityDetail',
          'Get-ApplicantProDomainId','ConvertTo-ApplicantProPay','ConvertFrom-ApplicantProJob',
          'ConvertFrom-ApplicantProDetail','Get-ApplicantProSitemapId','Get-ApplicantProJobs','Add-ApplicantProDetail',
          'Get-MicrosoftQuery','Get-MicrosoftGapText','Get-MicrosoftJobs','Get-RetryCoolOffWait',
          'Invoke-MicrosoftRetryPass','Get-WebTimeoutParameter','Get-GiveUpLevel',
          'Get-HttpFailure','Test-HttpNotFound','Test-NameFailure','Get-SiteDomain','Get-NameFailureLimit','Add-NameFailure','Invoke-WithRetry','Get-AdpHost','Get-AdpOtherHost','Get-AdpJobs',
          'Get-AdpMyJobsTenant','ConvertFrom-AdpMyJobsRequisition','Get-AdpMyJobs',
          'Get-SmartRecruitersBoard','ConvertFrom-SmartRecruitersBoard','Get-SmartRecruitersUrl',
          'ConvertFrom-SmartRecruitersJobPage','Get-SmartRecruitersJobs','Add-SmartRecruitersDetail',
          'Get-AshbyBoard','Format-AshbyAmount','ConvertFrom-AshbyJob','Get-AshbyJobs',
          'Get-JobviteBoard','ConvertTo-JobvitePlace','ConvertFrom-JobviteList','ConvertTo-JobvitePay',
          'ConvertFrom-JobvitePage','Get-JobviteJobs','Add-JobviteDetail',
          'Get-SuccessFactorsBase','ConvertTo-SuccessFactorsPlace','ConvertTo-SuccessFactorsDate',
          'ConvertFrom-SuccessFactorsList','ConvertFrom-SuccessFactorsPage','Get-SuccessFactorsSitemapPath',
          'ConvertFrom-SuccessFactorsFeed',
          'Get-SuccessFactorsJobs','Add-SuccessFactorsDetail',
          'Invoke-Utf8Json','Get-OracleSite','ConvertFrom-OracleSitePage','ConvertTo-OraclePlace','ConvertFrom-OracleList',
          'ConvertFrom-OracleDetail','Get-OracleJobs','Add-OracleDetail',
          'Get-EightfoldSite','ConvertFrom-EightfoldPage','Repair-EightfoldJson','ConvertTo-EightfoldPlace',
          'ConvertFrom-EightfoldList','ConvertFrom-EightfoldDetail','ConvertFrom-EightfoldSitemap',
          'Get-EightfoldSearch','Get-EightfoldJobs','Add-EightfoldDetail',
          'Get-TaleoSection','Invoke-TaleoText','ConvertTo-TaleoDate','ConvertTo-TaleoPlace','New-TaleoSearch',
          'ConvertFrom-TaleoList','Get-TaleoField','Get-TaleoName','ConvertFrom-TaleoHistory','ConvertFrom-TaleoRow',
          'Get-TaleoPay','ConvertFrom-TaleoPage','Get-TaleoSitemapId','Read-TaleoList','Read-TaleoPosting','Get-TaleoLink','Get-TaleoJobs','Add-TaleoDetail',
          'Get-IcimsForeignLocation','Add-IcimsDetail','ConvertTo-PostedDate')
$parts = @()

$assign = @($ast.FindAll({ param($n)
    $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and
    $n.Left.Extent.Text -eq '$Config' }, $true))
if ($assign.Count -eq 0) { throw 'Could not find the $Config assignment in the sweep script.' }
$parts += $assign[0].Extent.Text

# The search profile moved out of the script on 2026-10-06, so extracting $Config
# alone now yields the generic defaults only. Re-apply the real merge -- the same
# function the collector calls -- so these cases still test what actually runs.
# Pass -ProfilePath to point the whole suite at a different profile.
if (-not $ProfilePath) {
    $scriptDir   = Split-Path -Parent $SweepScript
    # Defaults to the SHIPPED pair so a fresh clone runs green with no setup:
    # the real targeting list (published deliberately -- it describes a search,
    # not a person) plus the EXAMPLE geography. Your own JobSweep.local.psd1 is
    # gitignored and is NOT the default -- point -ProfilePath at it to test it,
    # which is what Test-JobSweepProfile.ps1 does.
    $ProfilePath = @(
        (Join-Path $scriptDir 'JobSweep.targeting.psd1')
        (Join-Path $scriptDir 'JobSweep.local.example.psd1')
    )
}

$fns = @($ast.FindAll({ param($n)
    $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
    $want -contains $n.Name }, $true))
foreach ($f in $fns) { $parts += $f.Extent.Text }

$missing = @($want | Where-Object { $fns.Name -notcontains $_ })
if ($missing.Count -gt 0) { Write-Host "NOTE: not found in the sweep, skipped: $($missing -join ', ')" -ForegroundColor Yellow }

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("jobsweep-filters-{0}.ps1" -f ([guid]::NewGuid().ToString('N')))
Set-Content -LiteralPath $tmp -Value ($parts -join "`n`n") -Encoding utf8
try { . $tmp } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }

# Overlay the profile exactly as the collector does, using the collector's own
# merge function. Without this every title and location case below would be
# asserting against the bare defaults.
$Config = Merge-JobSweepProfile -Defaults $Config -ProfilePath $ProfilePath
Write-Host ("Profile: {0}" -f ($ProfilePath -join ' + ')) -ForegroundColor DarkGray

$pass = 0; $fail = 0; $skipped = 0
function Check {
    param([string]$What, $Got, $Want)
    if ("$Got" -eq "$Want") { $script:pass++ }
    else { $script:fail++; Write-Host ("  FAIL  {0}`n        got  '{1}'`n        want '{2}'" -f $What, $Got, $Want) -ForegroundColor Red }
}

# EXAMPLE-GEOGRAPHY CHECKS name the FICTIONAL region in JobSweep.local.example.psd1
# (Westmark, Harborview, Brookfield...). They hold only against that profile, so
# against your own they are skipped and COUNTED, never silently passed. Your own
# places belong in Test-JobSweepProfile.ps1, the private suite beside your profile.
$exampleGeo = @($ProfilePath | Where-Object { (Split-Path $_ -Leaf) -eq 'JobSweep.local.example.psd1' }).Count -gt 0
function CheckGeo {
    param([string]$What, $Got, $Want)
    if ($script:exampleGeo) { Check $What $Got $Want } else { $script:skipped++ }
}

# A check that throws stops the cases after it, but never the summary: the throw
# is counted as a FAIL and named, and the summary below still prints.
$stoppedBy = ''
try {

Write-Host "`n-- LOCATION: onsite still screened as before --"
CheckGeo 'Harborview onsite'        (Test-LocationMatch 'Harborview, WM').Ok            $true
CheckGeo 'Brookfield onsite'       (Test-LocationMatch 'Brookfield, WM').Ok           $true
Check 'Southgate onsite DROPS'   (Test-LocationMatch 'Southgate, WM').Ok             $false
Check 'Port Allen onsite DROPS'   (Test-LocationMatch 'Port Allen, WM').Ok             $false
Check 'Washington DC DROPS'   (Test-LocationMatch 'Washington, DC').Ok         $false
Check 'US-DC- form DROPS'     (Test-LocationMatch 'US-DC-Washington').Ok       $false
Check 'Austin onsite DROPS'   (Test-LocationMatch 'Austin, TX').Ok             $false
Check 'blank passes'          (Test-LocationMatch '').Ok                       $true

Write-Host "`n-- LOCATION: national remote now IN --"
Check 'Remote - US'           (Test-LocationMatch 'Remote - US').Ok            $true
Check 'Remote Texas'          (Test-LocationMatch 'Remote, Austin TX').Ok      $true
Check 'USA-Remote'            (Test-LocationMatch 'USA-Remote').Ok             $true
Check 'Work from home'        (Test-LocationMatch 'Work From Home').Ok         $true
Check 'remote beats commute'  (Test-LocationMatch 'Remote - Southgate, WM').Ok    $true
Check 'remote beats DC'       (Test-LocationMatch 'Remote - Washington, DC').Ok $true

Write-Host "`n-- LOCATION: outside the US still out, remote or not --"
Check 'Toronto DROPS'         (Test-LocationMatch 'Toronto, Ontario').Ok       $false
Check 'Remote India DROPS'    (Test-LocationMatch 'Remote - Bengaluru, India').Ok $false
Check 'Remote UK DROPS'       (Test-LocationMatch 'Remote, London, UK').Ok     $false

Write-Host "`n-- LOCATION: multi-city reqs go to judgement, not the bin (added 2026-09-19) --"
# Every one of these is a real string from sweep-2026-09-18-1923.
Check '4-city req KEPT'       (Test-LocationMatch 'Atlanta, GA | Washington, DC | Chicago, IL | New York, NY').Ok $true
Check 'multi-city req KEPT'    (Test-LocationMatch 'Main Campus | Austin, TX | Boston, MA | Washington, DC | Harborview, WM').Ok $true
Check 'N Locations KEPT'       (Test-LocationMatch '3 Locations').Ok               $true
Check 'single DC still DROPS'  (Test-LocationMatch 'Washington, DC').Ok            $false
Check 'single PaloAlto DROPS'  (Test-LocationMatch 'Palo Alto, CA').Ok             $false
Check 'multi-city non-US DROPS' (Test-LocationMatch 'Toronto, Ontario | London, UK').Ok $false

Write-Host "`n-- REMOTE VETTING --"
CheckGeo 'state excluded BLOCKS' (Test-RemoteFlags 'This role is remote. We are not able to hire in the following states: Westmark, Colorado.').Block 'remote role excludes your state of residence'
CheckGeo 'state ineligible BLOCKS' (Test-RemoteFlags 'Residents of California and Westmark are not eligible for this position.').Block 'remote role excludes your state of residence'
Check 'clean posting no block' (Test-RemoteFlags 'Fully remote across the United States. Competitive pay.').Block ''
$et = Test-RemoteFlags 'Candidates must provide coverage during Eastern Time business hours.'
Check 'ET flagged'  ($et.Flags -join '|')  'CHECK: Eastern-hours coverage stated -- confirm the start time in your time zone'
$hy = Test-RemoteFlags 'Remote, but must reside within commuting distance of our Chicago office.'
Check 'fake remote flagged' ($hy.Flags -join '|') 'CHECK: remote in name only -- requires living near an office'
Check 'blank text safe' (Test-RemoteFlags '').Block ''

Write-Host "`n-- TITLE: the regressions that have bitten before --"
Check 'Software Asset Manager KEPT'   (Test-TitleMatch 'Software Asset Manager').Ok        $true
Check 'IT Asset Manager KEPT'         (Test-TitleMatch 'Senior IT Asset Manager').Ok       $true
Check 'ITAM Governance Manager KEPT'  (Test-TitleMatch 'ITAM Governance Manager').Ok       $true
Check 'Service Desk Manager DROPS'    (Test-TitleMatch 'Service Desk Manager').Ok          $false
Check 'Supervisor DROPS'              (Test-TitleMatch 'Supervisor, Systems Support').Ok   $false
Check 'QA Analyst DROPS'              (Test-TitleMatch 'Quality Assurance Analyst').Ok     $false
Check 'Central Kitchen DROPS'         (Test-TitleMatch 'Central Kitchen Helper Clerk').Ok  $false
Check 'Williams name DROPS'           (Test-TitleMatch 'Williams Account Executive').Ok    $false
Check 'Endpoint Engineer KEPT'        (Test-TitleMatch 'Endpoint Engineer').Ok             $true
Check 'HW Asset Mgmt Developer KEPT'  (Test-TitleMatch 'Hardware Asset Management Technical Developer').Ok $true
Check 'SAM ServiceNow Dev KEPT'       (Test-TitleMatch 'ServiceNow Developer - Software Asset Management').Ok $true
Check 'Sr IT Asset Mgmt Analyst KEPT' (Test-TitleMatch 'Senior IT Asset Management Analyst').Ok $true
Check 'plain Developer still DROPS'   (Test-TitleMatch 'Senior Software Developer').Ok        $false
Check 'Engineering Manager DROPS'     (Test-TitleMatch 'Engineering Manager').Ok              $false

Write-Host "`n-- CLINICAL AND LICENSING: the Sept 10 sweep's false positives --"
Check 'Licensed Therapist DROPS'      (Test-TitleMatch 'Licensed Child, Youth & Family Therapist').Ok        $false
Check 'Mental Health Prof DROPS'      (Test-TitleMatch 'Mental Health Professional Licensed - CSS Adult').Ok $false
Check 'MH Therapist DROPS'            (Test-TitleMatch 'Mental Health Therapist (Licensed or Associate)').Ok $false
Check 'Peer Support Spec DROPS'       (Test-TitleMatch 'Certified Peer Support Specialist').Ok               $false
Check 'ORSA DROPS'                    (Test-TitleMatch 'Operations Research Systems Analyst (Orsa) Mid').Ok  $false
Check 'IT Contracts+Licensing KEPT'   (Test-TitleMatch 'IT Contracts & Licensing Specialist III').Ok         $true
Check 'Cust Licensing Mgr KEPT'       (Test-TitleMatch 'Customer Licensing Alignment Manager').Ok            $true
Check 'License Compliance Anly KEPT'  (Test-TitleMatch 'License Compliance Analyst').Ok                      $true
Check 'Software Licensing Anly KEPT'  (Test-TitleMatch 'Software Licensing Analyst').Ok                      $true

Write-Host "`n-- TITLE: the three reqs the sweep threw away on 2026-09-18 --"
Check 'IT Infra Administrator KEPT'   (Test-TitleMatch 'IT Infrastructure Administrator').Ok                 $true
Check 'Cloud Platform Engineer KEPT'  (Test-TitleMatch 'Cloud Platform Engineer - Azure').Ok                 $true
Check 'IT Engineer Apps KEPT'         (Test-TitleMatch 'IT Engineer Applications').Ok                        $true
Check 'Solutions Architect KEPT'      (Test-TitleMatch 'Senior Solutions Architect-Cloud').Ok                $true
Check 'Cloud Engineer KEPT'           (Test-TitleMatch 'Cloud Engineer II').Ok                               $true

Write-Host "`n-- TITLE: Microsoft Service Engineering and datacenter, added 2026-09-24 --"
# The sweep collected and discarded this exact title on 2026-09-23.
Check 'Platform Service Eng KEPT'     (Test-TitleMatch 'Platform Service Engineer [Service Engineering]').Ok $true
Check 'Service Engineer II KEPT'      (Test-TitleMatch 'Service Engineer II - Ads Platform').Ok              $true
Check 'Site Reliability Eng KEPT'     (Test-TitleMatch 'Senior Site Reliability Engineer').Ok                $true
Check 'Cloud Ops Engineer KEPT'       (Test-TitleMatch 'Cloud Operations Engineer').Ok                       $true
# ...and the exclude list must still win over every one of the five new patterns.
Check 'DC Program Manager DROPS'      (Test-TitleMatch 'Data Center IT Program Manager').Ok                  $false
Check 'SRE Manager DROPS'             (Test-TitleMatch 'Site Reliability Engineering Manager').Ok            $false
Check 'Service Eng Internship DROPS'  (Test-TitleMatch 'Service Engineer Internship').Ok                     $false
Check 'DC Sales Exec DROPS'           (Test-TitleMatch 'Data Center Account Executive').Ok                   $false
# 'data\s?cent' was removed again on 2026-09-24 -- datacenter-floor roles are gated on
# physical grounds now, so the keyword had nothing left to justify it.
Check 'Datacenter Eng no longer kept'  (Test-TitleMatch 'Datacenter Engineer').Ok                            $false

Write-Host "`n-- TITLE: aerospace engineering, added 2026-11-19 (1.8.5) --"
# A space company's board put these on the candidate list on 'systems engineer'
# week after week. Generic aerospace vocabulary drops them.
Check 'Avionics Systems Eng DROPS'      (Test-TitleMatch 'Avionics Systems Engineer III').Ok                         $false
Check 'Aerospace Systems Eng DROPS'     (Test-TitleMatch 'Aerospace Systems Engineer II').Ok                         $false
Check 'Spacecraft Verification DROPS'   (Test-TitleMatch 'Systems Engineer, Spacecraft Verification').Ok             $false
Check 'Safety and Reliability DROPS'    (Test-TitleMatch 'Program Safety and Reliability Senior Systems Engineer').Ok $false
Check 'Safety & Reliability DROPS'      (Test-TitleMatch 'Sr. System Safety & Reliability Systems Engineer').Ok      $false
Check 'Fluid Systems Eng DROPS'         (Test-TitleMatch 'Fluid Systems Engineer III - Third Stage').Ok              $false
Check 'Fluids Systems Eng DROPS'        (Test-TitleMatch 'Fluids Systems Engineer II').Ok                            $false
Check 'GN&C Systems Eng DROPS'          (Test-TitleMatch 'GN&C Systems Engineer II').Ok                              $false
Check 'GNC Systems Eng DROPS'           (Test-TitleMatch 'GNC Systems Engineer III').Ok                              $false
Check 'Propulsion Systems Eng DROPS'    (Test-TitleMatch 'Propulsion Systems Engineer').Ok                           $false
Check 'RF Systems Eng DROPS'            (Test-TitleMatch 'RF Systems Engineer III').Ok                               $false
Check 'Electrical Systems Eng DROPS'    (Test-TitleMatch 'Senior Electrical Systems Engineer').Ok                    $false
Check 'Electrical Power Eng DROPS'      (Test-TitleMatch 'Senior Systems Engineer - Electrical Power System').Ok     $false
Check 'Embedded Systems Eng DROPS'      (Test-TitleMatch 'Senior Embedded Systems Engineer').Ok                      $false
Check 'Mission Systems Eng DROPS'       (Test-TitleMatch 'Senior Mission Systems Engineer').Ok                       $false
Check 'Ground Systems Eng DROPS'        (Test-TitleMatch 'Sr. Ground Systems Engineer').Ok                           $false
Check 'Lunar Systems Eng DROPS'         (Test-TitleMatch 'Systems Engineer III - Fault Management, Lunar Lander').Ok $false
Check 'Autonomy Systems Eng DROPS'      (Test-TitleMatch 'Autonomy Software Systems Engineer II').Ok                 $false
Check 'Orbital platform eng DROPS'      (Test-TitleMatch 'Customer Platform Engineer III - Orbital Data Centers').Ok  $false
Check 'Avionics drop names the rule'    ((Test-TitleMatch 'Avionics Systems Engineer III').Reason -like '*avionics*') $true
# Left out on purpose: each of these is an IT title the same board posted.
Check 'Launch IT Support Analyst KEPT'  (Test-TitleMatch 'Launch Communications IT Support Analyst II').Ok            $true
Check 'Lunar Systems Admin KEPT'        (Test-TitleMatch 'Lunar Systems Administrator - Level 1').Ok                  $true
Check 'Identity Verification KEPT'      (Test-TitleMatch 'Identity Verification Analyst').Ok                          $true
Check 'Site Reliability Eng still KEPT' (Test-TitleMatch 'Senior Site Reliability Engineer').Ok                       $true
Check 'Endpoint Security Eng KEPT'      (Test-TitleMatch 'Endpoint Security Engineer III').Ok                         $true
Check 'M365 and Identity Admin KEPT'    (Test-TitleMatch 'Systems Administrator - M365 & Identity').Ok                $true
Check 'plain Systems Engineer KEPT'     (Test-TitleMatch 'Senior Systems Engineer').Ok                                $true
Check 'IT Systems Engineer KEPT'        (Test-TitleMatch 'IT Systems Engineer').Ok                                    $true

Write-Host "`n-- TITLE: well-being and wellness support roles, added 2026-11-19 (1.8.4) --"
# A hospital's "Well-being Support Specialist" reached the candidate list on
# 'support specialist' on 2026-11-18. It is a patient and staff support role.
Check 'Well-being Support Spec DROPS'  (Test-TitleMatch 'Well-being Support Specialist - Harborview Medical Center').Ok $false
Check 'Wellbeing (no hyphen) DROPS'    (Test-TitleMatch 'Wellbeing Support Specialist').Ok                    $false
Check 'Well being (space) DROPS'       (Test-TitleMatch 'Employee Well Being Support Analyst').Ok              $false
Check 'Wellness Support Spec DROPS'    (Test-TitleMatch 'Wellness Program Support Specialist').Ok              $false
Check 'Well-being drop names the rule' ((Test-TitleMatch 'Well-being Support Specialist').Reason -like '*well*being*') $true
# The plain target title is untouched.
Check 'IT Support Specialist still KEPT' (Test-TitleMatch 'IT Support Specialist II').Ok                       $true
Check 'Desktop Support Spec still KEPT'  (Test-TitleMatch 'Desktop Support Specialist').Ok                     $true

Write-Host "`n-- TITLE: client-care support specialists, added 2026-11-20 (1.11.1) --"
# The first dry run of the finder's new boards put these on the candidate list
# on 'support specialist'. Each is a human-services or branch role.
Check 'Crisis Support Spec DROPS'       (Test-TitleMatch 'Crisis Support Specialist (Day & Swing Shifts)').Ok  $false
Check 'Client Support Spec DROPS'       (Test-TitleMatch 'Client Support Specialist (On-Call)').Ok             $false
Check 'Family Support Spec DROPS'       (Test-TitleMatch 'Family Support Specialist').Ok                       $false
Check 'Resident Support Spec DROPS'     (Test-TitleMatch 'Bilingual Resident Support Specialist').Ok           $false
Check 'Clinical Support Spec DROPS'     (Test-TitleMatch 'Clinical Support Specialist - Day').Ok               $false
Check 'Member Support Spec DROPS'       (Test-TitleMatch 'Member Support Specialist (Harborview Branch)').Ok   $false
Check 'Crisis drop names the rule'      ((Test-TitleMatch 'Crisis Support Specialist').Reason -like '*crisis*') $true
# Client support with an IT word in the title is a help-desk role and stays.
Check 'IT Client Support Spec KEPT'     (Test-TitleMatch 'IT Client Support Specialist').Ok                    $true
Check 'Technical Client Support KEPT'   (Test-TitleMatch 'Technical Client Support Specialist II').Ok          $true
Check 'Desktop Client Support KEPT'     (Test-TitleMatch 'Client Support Specialist - Desktop').Ok             $true
# Clinical applications support is EHR work and is not a clinical support role.
Check 'Clinical Apps Support KEPT'      (Test-TitleMatch 'Clinical Applications Support Specialist').Ok        $true
Check 'Tech Support Spec still KEPT'    (Test-TitleMatch 'Tech Support Specialist I').Ok                       $true
Check 'Service Desk Support Spec KEPT'  (Test-TitleMatch 'Service Desk Support Specialist').Ok                 $true
# Added 2026-11-20 (1.12.1): two more from the first sweep of the finder's boards.
Check 'Housing Support Spec DROPS'      (Test-TitleMatch 'Housing Support Specialist').Ok                      $false
Check 'NICU Support Spec DROPS'         (Test-TitleMatch 'NICU Support Specialist (Per Diem / Day)').Ok        $false
Check 'NICU drop names the rule'        ((Test-TitleMatch 'NICU Support Specialist').Reason -like '*nicu*')    $true
# A university housing department's IT roles stay.
Check 'Housing dept IT Support KEPT'    (Test-TitleMatch 'IT Support Specialist, Housing & Food Services').Ok  $true
Check 'Housing dept Systems Admin KEPT' (Test-TitleMatch 'Systems Administrator - Housing and Food Services').Ok $true

Write-Host "`n-- TITLE: Microsoft customer support engineers, added 2026-11-18 (1.8.3) --"
# Three of these reached the candidate list on 'support engineer' on 2026-11-18.
# They are Microsoft's Customer Service & Support organisation: customer-facing.
Check 'MS Technical Support Eng DROPS'    (Test-TitleMatch 'Technical Support Engineer [Technical Support Engineering]').Ok        $false
Check 'MS Sr Technical Support Eng DROPS' (Test-TitleMatch 'Senior Technical Support Engineer [Technical Support Engineering]').Ok $false
Check 'MS TSE drop names the rule'        ((Test-TitleMatch 'Technical Support Engineer [Technical Support Engineering]').Reason -like '*technical support engineer*') $true
# Scoped to that title in that discipline. Elsewhere the title is still a target.
Check 'Technical Support Eng elsewhere KEPT' (Test-TitleMatch 'Technical Support Engineer II').Ok                               $true
Check 'MS Platform Service Eng still KEPT'   (Test-TitleMatch 'Platform Service Engineer [Service Engineering]').Ok             $true
Check 'IT support engineer still KEPT'       (Test-TitleMatch 'IT Support Engineer').Ok                                         $true

Write-Host "`n-- TITLE: the seven 'it ' patterns are word-anchored, added 2026-10-06 --"
# Found when a bank's "Senior Credit Analyst - CRE" reached the candidate list with
# Reason "title matched: it analyst" -- matching inside the word CredIT ANALYST.
# These must KEEP matching: the boundary sits before it, not inside the role word.
Check 'IT Analyst KEPT'               (Test-TitleMatch 'IT Analyst').Ok                                     $true
Check 'Senior IT Analyst KEPT'        (Test-TitleMatch 'Senior IT Analyst').Ok                              $true
Check 'IT Operations Analyst KEPT'    (Test-TitleMatch 'IT Operations Analyst').Ok                          $true
Check 'IT Specialist II KEPT'         (Test-TitleMatch 'IT Specialist II').Ok                               $true
Check 'IT Administrator KEPT'         (Test-TitleMatch 'IT Administrator').Ok                               $true
Check 'Lead IT Engineer KEPT'         (Test-TitleMatch 'Lead IT Engineer').Ok                               $true
Check 'IT Auditor II KEPT'            (Test-TitleMatch 'IT Auditor II').Ok                                  $true
Check 'Internal IT Audit Lead KEPT'   (Test-TitleMatch 'Internal IT Audit Lead').Ok                         $true
# ...and these must now DROP. Every one is a real financial-services title shape, which is
# why the bug only surfaced once a bank and an insurer were added to the Sources block.
Check 'Credit Analyst DROPS'          (Test-TitleMatch 'Senior Credit Analyst Cre').Ok                      $false
Check 'Credit Operations Spec DROPS'  (Test-TitleMatch 'Credit Operations Specialist').Ok                   $false
Check 'Deposit Operations Anly DROPS' (Test-TitleMatch 'Deposit Operations Analyst').Ok                     $false
Check 'Audit Analyst DROPS'           (Test-TitleMatch 'Audit Analyst').Ok                                  $false
Check 'Credit Administrator DROPS'    (Test-TitleMatch 'Credit Administrator').Ok                           $false
Check 'Credit Specialist DROPS'       (Test-TitleMatch 'Credit Specialist').Ok                              $false
Check 'Credit Audit Manager DROPS'    (Test-TitleMatch 'Credit Audit Manager').Ok                           $false
Check 'Credit Auditor DROPS'          (Test-TitleMatch 'Credit Auditor').Ok                                 $false
Check 'Summit Engineer DROPS'         (Test-TitleMatch 'Summit Engineer').Ok                                $false
Check 'Permit Specialist DROPS'       (Test-TitleMatch 'Permit Specialist').Ok                              $false

Write-Host "`n-- PHYSICAL DEMAND: threshold behaviour, and the boilerplate it must not eat --"
# Every case below passes -LiftingLimitLb EXPLICITLY. The function reads its default
# from the profile, so asserting against the default would make these cases depend on
# whoever's profile is loaded -- and the same assertion would then pass or fail purely
# on configuration. Pin the threshold here and the cases test the FUNCTION.
$lim = 25
$physCanonical = 'Ability to lift and rack equipment up to 50 lbs. and work in physically demanding data center environments'
Check 'canonical clause SCREENS OUT'   (@(Test-PhysicalDemand $physCanonical -LiftingLimitLb $lim | Where-Object { $_.Level -eq 'out' }).Count -ge 1) $true
Check '50 lb lift SCREENS OUT'         (@(Test-PhysicalDemand 'Must be able to lift up to 50 pounds.' -LiftingLimitLb $lim | Where-Object { $_.Level -eq 'out' }).Count) 1
Check '75 lbs+ SCREENS OUT'            (@(Test-PhysicalDemand 'Lifting 75 lbs+ required' -LiftingLimitLb $lim | Where-Object { $_.Level -eq 'out' }).Count) 1
Check 'physically demanding SCREENS'   (@(Test-PhysicalDemand 'This is a physically demanding role.' -LiftingLimitLb $lim | Where-Object { $_.Level -eq 'out' }).Count) 1
Check 'rack and stack SCREENS OUT'     (@(Test-PhysicalDemand 'Rack and stack servers on the floor.' -LiftingLimitLb $lim | Where-Object { $_.Level -eq 'out' }).Count) 1
# Accessibility boilerplate on an ordinary desk job must NOT cost a lead.
Check '10 lb boilerplate PASSES'       (@(Test-PhysicalDemand 'Must be able to lift up to 10 pounds occasionally.' -LiftingLimitLb $lim | Where-Object { $_.Level -eq 'out' }).Count) 0
Check 'a small figure PASSES'          (@(Test-PhysicalDemand 'Occasionally lift up to 20 lbs.' -LiftingLimitLb $lim | Where-Object { $_.Level -eq 'out' }).Count) 0
# THE THRESHOLD IS CONFIGURABLE, and that is the point of the parameter: the same
# posting screens out at one limit and passes at another.
Check 'same clause passes at 60'       (@(Test-PhysicalDemand 'Must be able to lift up to 50 pounds.' -LiftingLimitLb 60 | Where-Object { $_.Level -eq 'out' }).Count) 0
Check 'and screens out at 40'          (@(Test-PhysicalDemand 'Must be able to lift up to 50 pounds.' -LiftingLimitLb 40 | Where-Object { $_.Level -eq 'out' }).Count) 1
Check 'desk job PASSES'                (@(Test-PhysicalDemand 'Prolonged periods sitting at a desk and working on a computer.' -LiftingLimitLb $lim).Count) 0
Check 'empty text PASSES'              (@(Test-PhysicalDemand '').Count)                                     0
# Softer phrases flag for a human rather than dropping the lead.
Check 'ladders FLAG not drop'          (@(Test-PhysicalDemand 'May require climbing ladders.' | Where-Object { $_.Level -eq 'check' }).Count) 1
Check 'ladders does NOT screen out'    (@(Test-PhysicalDemand 'May require climbing ladders.' | Where-Object { $_.Level -eq 'out' }).Count)   0
# The new keywords must not reopen anything the exclude list already closed.
Check 'Infra Manager still DROPS'     (Test-TitleMatch 'Infrastructure Manager').Ok                          $false
Check 'Infra Director still DROPS'    (Test-TitleMatch 'Director of Infrastructure').Ok                      $false
Check 'Platform SWE still DROPS'      (Test-TitleMatch 'Platform Software Engineer').Ok                      $false

# The commute-geography cases moved to Test-JobSweepProfile.ps1 on 2026-10-12.
# They asserted on the author's own suburb boundary, which lives in the gitignored
# JobSweep.local.psd1 -- so they could only ever pass against that one profile.
# Point -ProfilePath at your own local profile and assert your own cities there.

Write-Host "`n-- DEVELOPER IN DISGUISE: a systems title over an engineering job --"
$sysadmin = @'
Senior Systems Engineer. Administer Windows Server and Linux infrastructure, manage
patching and configuration, support end users, write PowerShell scripts to automate
routine tasks, and maintain documentation and runbooks. On-call rotation.
'@
$devrole = @'
Senior Systems Engineer. You will design and develop software services for our research
platform. 5+ years of software engineering experience. Proficiency in Python and C++.
Participate in code reviews and pull requests, write unit tests, and own features through
the software development lifecycle. Degree in Computer Science or equivalent.
'@
$borderline = @'
Systems Administrator. Automate provisioning with PowerShell and Python. You will
participate in code reviews for infrastructure-as-code changes.
'@
Check 'real sysadmin NOT flagged'   (@(Test-DeveloperRole $sysadmin).Count)                    0
Check 'developer role IS flagged'   ([bool](@(Test-DeveloperRole $devrole).Count -ge 2))       $true
Check 'borderline needs 2 signals'  (@(Test-DeveloperRole $borderline).Count -eq 1)            $false
Check 'blank text safe'             (@(Test-DeveloperRole '').Count)                           0
Check 'C++ proficiency detected'    ([bool](@(Test-DeveloperRole "Proficiency in Python and C++. Write unit tests.") -contains 'compiled-language proficiency')) $true
Check 'C# proficiency detected'     ([bool](@(Test-DeveloperRole "Proficiency in C#. Participate in code reviews.")     -contains 'compiled-language proficiency')) $true
$sig = @(Test-DeveloperRole $devrole)
Write-Host ("        signals on the developer posting: {0}" -f ($sig -join '; '))

Write-Host "`n-- LICENCE / DEGREE --"
Check 'licence required'  ([bool](Test-LicenceRequired 'Valid driver''s license and reliable transportation required.')) $true
Check 'no licence'        ([bool](Test-LicenceRequired 'Fully remote role.')) $false
Check 'hard degree'       (Get-DegreeFlag 'MINIMUM QUALIFICATIONS: Bachelor''s degree in Information Technology.') 'hard'
Check 'equivalency'       (Get-DegreeFlag 'Bachelor''s degree or equivalent combination of education and experience.') 'equivalency'
Check 'no degree asked'   (Get-DegreeFlag 'Three years of professional experience.') 'none'
Check 'blank unknown'     (Get-DegreeFlag '') 'unknown'
# 1.16.1: "BS or BA Degree" was read as no degree (2026-11-30 licensing manager posting).
Check 'BS or BA + and/or equivalent' (Get-DegreeFlag 'BS or BA Degree and/or equivalent working experience.') 'equivalency'
Check 'BS or BA hard'        (Get-DegreeFlag 'Requirements: BS or BA Degree required.') 'hard'
Check 'B.S. or B.A. hard'    (Get-DegreeFlag 'B.S. or B.A. in Computer Science.') 'hard'
Check 'BA or BS hard'        (Get-DegreeFlag 'A BA or BS in a related field.') 'hard'
Check 'BS and BA hard'       (Get-DegreeFlag 'Holds a BS and BA.') 'hard'
Check 'BS degree hard'       (Get-DegreeFlag 'BS degree in Information Systems.') 'hard'
Check 'B.A. degree equiv'    (Get-DegreeFlag 'B.A. degree or equivalent experience.') 'equivalency'
Check 'BASIC not a degree'   (Get-DegreeFlag 'BASIC and Bash scripting.') 'none'
Check 'BSA/BAS not a degree' (Get-DegreeFlag 'BSA or BASF experience; CBS or ABC media.') 'none'
Check 'BA assessment none'   (Get-DegreeFlag 'Complete a BA assessment.') 'none'
Check 'BS or BA to drop'     (Get-DegreeScreen (Get-DegreeFlag 'BS or BA Degree required.') 'drop') 'out'

Write-Host "`n-- PAY RANGE: salary scale still works, hourly bands now do too (added 2026-09-20) --"
# Salary scale -- the behaviour that already worked and must not regress.
Check 'annual with en dash'   (Get-PayRange ('Salary range is $78,000 ' + [char]0x2013 + ' $180,000 per year')) ('$78,000 ' + [char]0x2013 + ' $180,000 per year')
Check 'monthly band'          (Get-PayRange 'Salary range of $8,960-$12,120 per month (dependent upon experience)') '$8,960-$12,120'
Check 'annual hyphen'         (Get-PayRange 'Base is $71,500-$83,200 and the recruiter says') '$71,500-$83,200'
Check 'trailing comma gone'   (Get-PayRange 'Salary range is $78,000 to $180,000, with a midpoint') '$78,000 to $180,000'
# Hourly bands under $100 -- every one of these returned EMPTY before today.
Check 'hourly no dollar 2nd'  (Get-PayRange 'The rate is $60-70/hr for this engagement') '$60-70/hr'
Check 'hourly en dash'        (Get-PayRange ('band is $32' + [char]0x2013 + '$46/hr and you were submitted')) ('$32' + [char]0x2013 + '$46/hr')
Check 'hourly with cents'     (Get-PayRange 'Pay is $34.35 - $46.20 per hour depending on experience') '$34.35 - $46.20 per hour'
Check 'hourly spelled out'    (Get-PayRange '$25 to $32 an hour') '$25 to $32 an hour'
# Prose that must NOT be read as pay. This is what branch 1's width requirement protects.
Check 'copay not pay'         (Get-PayRange 'a $5 to $10 copay applies') ''
Check 'single figure not pay' (Get-PayRange 'zero-dollar premiums with $10 copays, dental, vision') ''
Check 'percentage not pay'    (Get-PayRange 'Add the bonus of up to 12% and a retirement contribution') ''
Check 'lone rate not a range' (Get-PayRange 'and $46/hr on W-2 with benefits') ''
Check 'tuition cap not pay'   (Get-PayRange 'will pay up to $5,000 annually for approved tuition') ''
Check 'blank text safe'       (Get-PayRange '') ''

Write-Host "`n-- PAY RANGE: shapes real sweeps left blank (added 2026-11-03) --"
# A check of every real sweep found Pay blank on 47 postings that stated pay. Each case is
# one shape that was missed; none of them ever produced a wrong figure, only an empty one.
Check 'html em dash spans'    (Get-PayRange '<div class="pay-range"><span>$150,000</span><span class="divider">&mdash;</span><span>$190,000 USD</span></div>') ('$150,000 ' + [char]0x2014 + ' $190,000')
Check 'k figures'             (Get-PayRange 'Salary range is $70k to $150k, with a midpoint of $110k.') '$70k to $150k'
Check 'min max labelled yr'   (Get-PayRange "Pay Range Minimum:`n`$64,500.00 annual Pay Range Maximum:`n`$91,200.00 annual Other Compensation") '$64,500.00 - $91,200.00 per year'
Check 'min max short hourly'  (Get-PayRange "Min`n`nUSD `$24.10/Hr.`n`nMax`n`nUSD `$29.90/Hr.`n`nQualifications") '$24.10 - $29.90 per hour'
Check 'hourly unit first'     (Get-PayRange 'The hourly pay range for this position is from $31.10 to $44.60 and pay offered') '$31.10 to $44.60 per hour'
Check 'pay range cents only'  (Get-PayRange 'Pay Range is $21.40-$33.80') '$21.40-$33.80'
Check 'USD before each side'  (Get-PayRange 'Pay Range USD $18.00 - USD $21.00 /Hr. Overview') '$18.00 - USD $21.00 /Hr'
# Still not pay: these sat in the same real postings and must stay blank.
Check 'sign-on bonus not pay' (Get-PayRange 'Potentially up to $5,000 sign on bonus for qualified external candidates!') ''
Check 'revenue not pay'       (Get-PayRange 'the platform processes over 110M transactions and $40B annually.') ''
Check 'placeholder band'      (Get-PayRange '<span>$1</span><span class="divider">&mdash;</span><span>$2 USD</span>') ''
Check 'open-ended figure'     (Get-PayRange 'The range for this position is from $120,000+ with offers contingent') ''
# 1.22.1: three wordings a live sweep left blank, for any provider.
Check 'between, yearly'       (Get-PayRange 'Expected base pay rates for the role will be between $72,000 and $138,000 per year at the commencement of employment. However') '$72,000 - $138,000 per year'
Check 'between, no unit'      (Get-PayRange 'Your salary will be between $92,000 and $118,500, plus a bonus') '$92,000 - $118,500'
Check 'between, k figures'    (Get-PayRange 'compensation is between $90k and $120k') '$90k - $120k'
Check 'between, hourly'       (Get-PayRange 'The hourly rate is between $31.10 and $44.60 per hour') '$31.10 - $44.60 per hour'
Check 'USD after, no dollar'  (Get-PayRange 'The target salary range for this position is 98,000 - 121,000 USD. The salary offered') '$98,000 - $121,000'
Check 'USD before, no dollar' (Get-PayRange 'Annual salary: USD 98,000 to 121,000 per year') '$98,000 - $121,000 per year'
Check 'between, floor applies' ((Test-PayFloor (Get-PayRange 'base pay is between $50,000 and $60,000 per year') -Floor 80000) -like 'pay tops out at about $60,000*') $true
Check 'USD after each side'   (Get-PayRange 'The base salary is $71,500.00 USD to $93,500.00 USD annually.') '$71,500.00 USD to $93,500.00 USD annually'
Check 'USD after, dash'       (Get-PayRange 'Salary: $71,500 USD - $93,500 USD plus bonus') '$71,500 USD - $93,500'
Check 'USD after, hourly'     (Get-PayRange 'Pays $31.25 USD to $42.75 USD per hour') '$31.25 USD to $42.75 USD per hour'
Check 'USD after, yearly top' (Get-AnnualPayTop (Get-PayRange 'Salary: $71,500 USD - $93,500 USD')) 93500
Check 'USD after a copay'     (Get-PayRange 'Copays run from $5 USD to $10 USD per visit') ''
Check 'pay scale, cents only' (Get-PayRange 'The pay scale is $38.40 - $55.90 USD. However') '$38.40 - $55.90'
Check 'pay range, longer label' (Get-PayRange 'Pay Range for in-state applicants is $28.15 - $40.25') '$28.15 - $40.25'
Check 'budget between not pay' (Get-PayRange 'Manage budgets between $100,000 and $500,000 per year.') ''
Check 'pay in another sentence' (Get-PayRange 'We offer great pay. Projects run between $100,000 and $500,000.') ''
Check 'other currency not pay' (Get-PayRange 'The salary range for this position is 98,000 - 121,000 CAD.') ''
Check 'plain numbers not pay' (Get-PayRange 'Our pay team supports 10,000 - 12,000 employees') ''
Check 'copay between not pay' (Get-PayRange 'Your pay plan has copays between $5 and $10') ''
Check 'copay still not pay'   (Get-PayRange 'Pay Range: a $5.00 to $10.00 copay applies') ''

Write-Host "`n-- DAYFORCE: search postings and detail pay (added 2026-11-03) --"
# Shapes from a live board, with every value invented. The search gives text and
# locations; pay comes only from the detail call's jobPostingAttributes.
$dfJson = @'
[
  { "jobPostingId": 9101, "jobReqId": 4402, "jobTitle": "Endpoint Engineer",
    "postingStartTimestampUTC": "2026-10-30T16:00:00Z", "hasVirtualLocation": false,
    "jobDescription": "<p>Manage <b>Intune</b>.</p>",
    "postingLocations": [ { "cityName": "Harborview", "stateCode": "WM", "formattedAddress": "1 Dock St, Harborview, WM" },
                          { "cityName": "Brookfield", "stateCode": "WM" },
                          { "cityName": "Harborview", "stateCode": "WM" } ] },
  { "jobPostingId": 9102, "jobTitle": "Desktop Support Analyst", "hasVirtualLocation": true,
    "postingLocations": [ { "cityName": "Harborview", "stateCode": "WM" } ] },
  { "jobPostingId": 9103, "jobTitle": "Systems Administrator", "hasVirtualLocation": true, "postingLocations": [] },
  { "jobPostingId": 9104, "jobTitle": "IT Technician", "postingLocations": [ { "formattedAddress": "Millbrook Campus" } ] }
]
'@ | ConvertFrom-Json
$df = @($dfJson | ForEach-Object { ConvertFrom-DayforcePosting $_ })
Check 'df id'                   $df[0].Id        '9101'
Check 'df board number, default' $df[0].BoardNo  '1'
Check 'df req # from jobReqId'  $df[0].ReqId     '4402'
Check 'df req # falls back'     $df[1].ReqId     '9102'
Check 'df title'                $df[0].Title     'Endpoint Engineer'
Check 'df posted'               $df[0].Posted    '2026-10-30T16:00:00Z'
Check 'df locations deduped'    $df[0].Location  'Harborview, WM | Brookfield, WM'
Check 'df onsite not remote'    $df[0].Remote    $false
Check 'df virtual + office'     $df[1].Location  'Remote | Harborview, WM'
Check 'df virtual only'         $df[2].Location  'Remote'
Check 'df address fallback'     $df[3].Location  'Millbrook Campus'
Check 'df no description'       $df[1].Html      ''
Check 'df virtual reads remote' (Test-LocationMatch $df[1].Location).Ok $true
Check 'df virtual is remote'    (Test-IsRemote $df[2].Location) $true

$dfAttr = { param($pairs) @($pairs.GetEnumerator() | ForEach-Object { [pscustomobject]@{ name = $_.Key; value = $_.Value } }) }
Check 'df pay salary'           (Get-DayforcePay (& $dfAttr @{ HiringMinRate = '85000'; HiringMaxRate = '105000'; PayType = 'Salary' })) '$85,000 - $105,000'
Check 'df pay hourly by type'   (Get-DayforcePay (& $dfAttr @{ HiringMinRate = '24.1'; HiringMaxRate = '29.9'; PayType = 'Hourly' })) '$24.10 - $29.90 per hour'
Check 'df pay hourly by size'   (Get-DayforcePay (& $dfAttr @{ HiringMinRate = '31.10'; HiringMaxRate = '44.60' })) '$31.10 - $44.60 per hour'
Check 'df pay commas and $'     (Get-DayforcePay (& $dfAttr @{ HiringMinRate = '$70,000.00'; HiringMaxRate = '$90,000.00' })) '$70,000 - $90,000'
Check 'df lone min not pay'     (Get-DayforcePay (& $dfAttr @{ HiringMinRate = '85000'; PayType = 'Salary' })) ''
Check 'df max below min'        (Get-DayforcePay (& $dfAttr @{ HiringMinRate = '90000'; HiringMaxRate = '80000' })) ''
Check 'df zero not pay'         (Get-DayforcePay (& $dfAttr @{ HiringMinRate = '0'; HiringMaxRate = '0' })) ''
Check 'df no attributes'        (Get-DayforcePay @()) ''
Check 'df other value key'      (Get-DayforcePay @([pscustomobject]@{ name = 'HiringMinRate'; attributeValue = '60000' },
                                                  [pscustomobject]@{ name = 'HiringMaxRate'; attributeValue = '75000' })) '$60,000 - $75,000'

# 1.23.3: the reader itself, on an employer's second board.
function Get-DayforceSession { param($Namespace) $null = $Namespace; return @{ Headers = @{}; Session = $null } }
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '', Justification = 'Test stand-in for the collector''s own Write-Log; it drops the lines.')]
    param([string]$Message, [string]$Level = 'INFO') $null = $Message, $Level }
function Invoke-Json { param($Uri, $Method, $Body, $Headers, $WebSession, $Label)
    $null = $Uri, $Method, $Headers, $WebSession, $Label
    if ($Body.paginationStart -gt 0) { return [pscustomobject]@{ maxCount = 2; jobPostings = @() } }
    return [pscustomobject]@{ maxCount = 2; jobPostings = @(
        [pscustomobject]@{ jobPostingId = 9201; jobReqId = 4410; jobBoardId = 4; jobTitle = 'Store Lead' }
        [pscustomobject]@{ jobPostingId = 9202; jobReqId = 4410; jobBoardId = 4; jobTitle = 'IT Technician' }) }
}
$script:Throttle = 0
$dfRead = @(Get-DayforceJobs @{ Provider = 'Dayforce'; Company = 'Example'; Namespace = 'example'; Board = 'SECOND' })
Check 'df reader: both postings under one number' (($dfRead | ForEach-Object { "$($_.ReqId)/$($_.PostingId)" }) -join ' ') '4410/9201 4410/9202'
Check 'df reader: detail under its own board number' $dfRead[1].DetailPath 'https://jobs.dayforcehcm.com/api/geo/example/jobposting/example/en-US/4/9202'
Remove-Item Function:\Get-DayforceSession, Function:\Write-Log, Function:\Invoke-Json

# ---- REMOTE STATED IN THE TITLE, added 2026-09-21 ------------------------
# An employer filing a fully remote req against its out-of-state head office.
Check 'head-office title rescue' (Test-LocationMatch 'Springfield, IL' 'Engineer, Endpoint - Remote').Ok $true
Check 'title Remote, Sr SysAdmin' (Test-LocationMatch 'Chicago, IL' 'Sr Systems Administrator (Remote)').Ok $true
Check 'title WFH'                (Test-LocationMatch 'Dallas, TX' 'Desktop Engineer - Work From Home').Ok $true
# The narrowness of RemoteTitlePatterns is the point -- these must NOT be rescued.
Check 'Distributed NOT remote'   (Test-LocationMatch 'Austin, TX' 'Distributed Systems Engineer').Ok      $false
Check 'Virtual Desktop NOT rem'  (Test-LocationMatch 'Austin, TX' 'Virtual Desktop Infrastructure Engineer').Ok $false
Check 'plain title unaffected'   (Test-LocationMatch 'Palo Alto, CA' 'Systems Administrator').Ok          $false
# LocationExclude still wins over a remote title.
Check 'India beats remote title' (Test-LocationMatch 'Bengaluru, India' 'Endpoint Engineer - Remote').Ok  $false
Check 'UK beats remote title'    (Test-LocationMatch 'London, UK' 'Systems Engineer (Remote)').Ok         $false
# A profile may leave out the optional lists, added 2.0.0. It used to pass the
# startup check and stop the run at the first posting.
$bareResult = & {
    . ([scriptblock]::Create($assign[0].Extent.Text))
    foreach ($k in 'TitleInclude', 'TitleExclude', 'LocationInclude') { $Config[$k] = @('harborview') }
    '{0}|{1}|{2}|{3}' -f (Test-LocationMatch 'Harborview, WM').Ok, (Test-LocationMatch 'Palo Alto, CA').Ok,
        (Test-TitleMatch 'Night Baker').Ok, (Test-RemoteFlags 'Work from anywhere in the country.').Block
}
Check 'optional lists left out of a profile' $bareResult 'True|False|False|'
# No title supplied -- every existing call path must behave exactly as before.
CheckGeo 'no title, Harborview KEPT'   (Test-LocationMatch 'Harborview, WM').Ok                                    $true
Check 'no title, PaloAlto DROPS' (Test-LocationMatch 'Palo Alto, CA').Ok                                  $false
Check 'blank title safe'         (Test-IsRemoteTitle '')                                                  $false
Check 'null title safe'          (Test-IsRemoteTitle $null)                                               $false

# ---- LEGAL TITLES, added 2026-09-21 --------------------------------------
# The 'infrastructure' keyword's first false positive, on its first live run.
Check 'Infra Counsel DROPS'   (Test-TitleMatch 'Compute & Infrastructure Counsel, Real Estate').Ok $false
Check 'Attorney DROPS'        (Test-TitleMatch 'Attorney, Technology Transactions').Ok             $false
Check 'Paralegal DROPS'       (Test-TitleMatch 'Senior Paralegal, Infrastructure').Ok              $false
# 'counsel' must not eat the counselling exclusions' neighbours or any target title.
Check 'Infra Engineer KEPT'   (Test-TitleMatch 'Infrastructure Engineer').Ok                       $true
Check 'Cloud Engineer KEPT'   (Test-TitleMatch 'Cloud Engineer').Ok                                $true

# ---- WORKSITE CHECK, added 2026-09-22, renamed 2026-10-12 ----
# Brookfield and Millbrook stay IN SCOPE -- the check rides along as a question.
# Asserted on the CHECK: prefix, never the note text: the note comes from the
# profile, so the shipped suite and the private one see different wording.
CheckGeo 'Brookfield still KEPT'    (Test-LocationMatch 'Brookfield, WM').Ok                         $true
CheckGeo 'Millbrook still KEPT'     (Test-LocationMatch 'Millbrook, WM').Ok                          $true
CheckGeo 'Brookfield carries check' ((Test-LocationMatch 'Brookfield, WM').Check -like 'CHECK:*')    $true
CheckGeo 'Millbrook carries check'  ((Test-LocationMatch 'Millbrook, WM').Check -like 'CHECK:*')     $true
# Harborview and plain-state matches must NOT carry it.
Check 'Harborview no check'       ([bool](Test-LocationMatch 'Harborview, WM').Check)               $false
Check 'bare state no check'       ([bool](Test-LocationMatch 'Elmwood Westmark').Check)        $false
# Remote returns before the include loop, so no worksite question applies.
Check 'Remote Brookfield no chk' ([bool](Test-LocationMatch 'Remote - Brookfield, WM').Check)     $false
Check 'Remote Brookfield KEPT'   (Test-LocationMatch 'Remote - Brookfield, WM').Ok                $true
# Multi-city already goes to judgement, so it returns before the check too.
Check 'multi-city no check'    ([bool](Test-LocationMatch 'Harborview, WM | Brookfield, WM').Check) $false
# The nearby cities that were ALREADY out of scope must stay out.
Check 'Northbay still DROPS'   (Test-LocationMatch 'Northbay, WM').Ok                         $false
Check 'Cedarton still DROPS'    (Test-LocationMatch 'Cedarton, WM').Ok                          $false
Check 'Pinecrest still DROPS'   (Test-LocationMatch 'Pinecrest, WM').Ok                         $false
Check 'Southgate still DROPS'     (Test-LocationMatch 'Southgate, WM').Ok                           $false
# Substring safety: no false trigger on an unrelated string.
Check 'no check on Palo Alto'  ([bool](Test-LocationMatch 'Palo Alto, CA').Check)             $false

# ---- REGION CHECK, added 2026-10-12 --------------------------------------
# A string that names a REGION names no city, so no city rule can judge it.
# MEASURED before the fix, against both the example and the real profile:
#   "Greater Harborview Area"  -> in scope, NO FLAG   (matched LocationInclude on
#                              the substring 'harborview', while Maplewood and Port Allen
#                              sit inside that region and are out of scope)
#   "Eastshore, WM"          -> DROPPED outright    (by an earlier check that
#                              matched only city names)
# Two silent failures in opposite directions. Both are now questions.
CheckGeo 'Greater Harborview KEPT'   (Test-LocationMatch 'Greater Harborview Area').Ok                 $true
CheckGeo 'Greater Harborview flags'  ((Test-LocationMatch 'Greater Harborview Area').Check -like 'CHECK:*') $true
CheckGeo 'Harborview Metro flags'    ((Test-LocationMatch 'Harborview Metropolitan Area').Check -like 'CHECK:*') $true
CheckGeo 'Harbor Bay KEPT'       (Test-LocationMatch 'Harbor Bay Region').Ok                   $true
CheckGeo 'Harbor Bay flags'      ((Test-LocationMatch 'Harbor Bay Region').Check -like 'CHECK:*') $true
CheckGeo 'Eastshore KEPT not drop' (Test-LocationMatch 'Eastshore, WM').Ok                         $true
CheckGeo 'Eastshore flags'         ((Test-LocationMatch 'Eastshore, WM').Check -like 'CHECK:*')    $true
CheckGeo 'Harbor County flags'      ((Test-LocationMatch 'Harbor County, WM').Check -like 'CHECK:*') $true
CheckGeo 'North Coast KEPT'        (Test-LocationMatch 'North Coast').Ok                    $true

# ORDERING IS LOAD-BEARING, so assert it rather than trusting the line order.
# Before LocationInclude: 'Greater Harborview Area' contains 'harborview', which is in
# LocationInclude. If the region loop ran second this would read 'location in
# scope' and carry no flag -- exactly the bug being fixed.
CheckGeo 'region beats include'   ((Test-LocationMatch 'Greater Harborview Area').Reason -like 'region named*') $true
# After CommuteExclude: a region phrase that also names an excluded city is still
# dropped. Synthetic string -- 'washington dc' is in CommuteExclude in both the
# example and the real profile, which is what makes this assertion portable.
Check 'commute beats region'   (Test-LocationMatch 'Harbor Bay / Washington DC').Ok          $false
# A plain city must not pick up a region flag.
Check 'Harborview no region flag' ([bool](Test-LocationMatch 'Harborview, WM').Check)               $false
CheckGeo 'Brookfield reason intact' ((Test-LocationMatch 'Brookfield, WM').Reason)        'location in scope'

# ---- AN UNKNOWN PROFILE KEY STOPS THE RUN, added 2026-10-12 --------------
# Merging is replace-by-key, so before this a stale key was carried into $Config
# and never read. Renaming a key (as WorksiteCheck was, on 2026-10-12) without
# updating the profile would have silently switched that filter off. This is the
# guard that makes any future rename fail loudly instead.
$badProfile = Join-Path ([IO.Path]::GetTempPath()) ("jobsweep-badkey-{0}.psd1" -f ([guid]::NewGuid().ToString('N')))
Set-Content -LiteralPath $badProfile -Value "@{ OldCityCheck = @('brookfield') }" -Encoding utf8
$threw = $false; $msg = ''
try   { Merge-JobSweepProfile -Defaults $Config -ProfilePath @($badProfile) | Out-Null }
catch { $threw = $true; $msg = "$_" }
Remove-Item -LiteralPath $badProfile -Force -ErrorAction SilentlyContinue
Check 'stale key throws'       $threw                                                         $true
Check 'error names the key'    ($msg -like '*OldCityCheck*')                                  $true
Check 'error lists valid keys' ($msg -like '*WorksiteCheck*')                                 $true

Write-Host "`n-- CLEARANCE: required, path, preferred, and the words that only look like it (added 2026-11-03) --"
# Every case passes -Mode, so the result does not depend on the profile under test.
$clr = { param($t, $m) $h = @(Test-ClearanceRequired $t $m); if ($h.Count) { "$($h[0].Level): $($h[0].Why)" } else { 'none' } }
Check 'active Secret drops'       (& $clr 'Candidates must have an active Secret clearance.' 'drop')            'out: requires an active Secret clearance'
Check 'TS/SCI alone drops'        (& $clr 'TS/SCI with polygraph.' 'drop')                                       'out: requires an active TS/SCI clearance'
Check 'TS-SCI spelling drops'     (& $clr 'Requires TS-SCI.' 'drop')                                             'out: requires an active TS/SCI clearance'
Check 'Top Secret named'          (& $clr 'A current Top Secret clearance is required.' 'drop')                  'out: requires an active Top Secret clearance'
Check 'check mode keeps it'       (& $clr 'Candidates must have an active Secret clearance.' 'check')           'check: requires an active Secret clearance'
Check 'off mode ignores it'       (& $clr 'Candidates must have an active Secret clearance.' 'off')             'none'
Check 'ability to obtain is path' (& $clr 'Must be able to obtain a Secret clearance.' 'drop')                   'check: Secret, with a path to obtain it'
Check 'obtain within 90 days'     (& $clr 'You will be required to obtain a Secret clearance within 90 days of hire.' 'drop') 'check: Secret, with a path to obtain it'
Check 'or ability to obtain'      (& $clr 'Active Secret clearance or the ability to obtain one.' 'drop')       'check: Secret, with a path to obtain it'
Check 'active plus path drops'    (& $clr 'Active Secret clearance and the ability to obtain TS/SCI.' 'drop')    'out: requires an active TS/SCI clearance'
Check 'preferred is not required' (& $clr 'An active Secret clearance is preferred.' 'drop')                     'check: Secret preferred, not required'
Check 'must beats preferred'      (& $clr 'Must hold TS/SCI; CISSP preferred.' 'drop')                          'out: requires an active TS/SCI clearance'
Check 'trade secrets not a hit'   (& $clr 'You will protect trade secrets and confidential data.' 'drop')        'none'
Check 'secret sauce not a hit'    (& $clr 'Our secret is great people.' 'drop')                                  'none'
Check 'no clearance needed'       (& $clr 'No security clearance is required for this role.' 'drop')             'none'
Check 'public trust not covered'  (& $clr 'Must be able to pass a Public Trust investigation.' 'drop')            'none'
Check 'blank text'                (& $clr '' 'drop')                                                              'none'
Check 'line break splits'         (& $clr "Requirements`nActive TS/SCI`nBenefits: 401k" 'drop')                  'out: requires an active TS/SCI clearance'
# With no -Mode the profile's ClearanceScreen decides, and with none set the default is check.
# Set-Variable makes a local $Config that the function reads through dynamic scope.
Check 'default mode is check'     (& { Set-Variable -Name Config -Value @{}; @(Test-ClearanceRequired 'Active Secret clearance.')[0].Level }) 'check'
Check 'profile drop is read'      (& { Set-Variable -Name Config -Value @{ ClearanceScreen = 'drop' }; @(Test-ClearanceRequired 'Active Secret clearance.')[0].Level }) 'out'

# A misspelt ClearanceScreen value stops the run rather than falling back quietly.
$badMode = Join-Path ([IO.Path]::GetTempPath()) ("jobsweep-badmode-{0}.psd1" -f ([guid]::NewGuid().ToString('N')))
Set-Content -LiteralPath $badMode -Value "@{ ClearanceScreen = 'dorp' }" -Encoding utf8
$threw = $false; $msg = ''
try   { Merge-JobSweepProfile -Defaults $Config -ProfilePath @($badMode) | Out-Null }
catch { $threw = $true; $msg = "$_" }
Remove-Item -LiteralPath $badMode -Force -ErrorAction SilentlyContinue
Check 'bad ClearanceScreen throws'  $threw                    $true
Check 'error names the value'       ($msg -like "*'dorp'*")   $true

Write-Host "`n-- PROPERTY ASSET MANAGER: protected title, real-estate job (added 2026-11-23) --"
$pam = { param($ti, $tx) $h = @(Test-PropertyAssetManager $ti $tx); if ($h.Count) { $h -join ', ' } else { 'keep' } }
$propText = 'Oversee a portfolio of 40 affordable housing properties. Monitor occupancy and LIHTC compliance, and work with property managers on capital needs.'
$itText   = 'Own the IT asset lifecycle in ServiceNow: hardware asset records, software licence compliance and endpoint refresh.'
Check 'housing word in title drops'    (& $pam 'Affordable Housing - Asset Manager' '')            'affordable housing'
Check 'real estate in title drops'     (& $pam 'Real Estate Asset Manager' $itText)                'real estate'
Check 'property in title drops'        (& $pam 'Asset Manager, Multifamily Properties' '')         'property, multifamily'
Check 'property text drops'            (& $pam 'Asset Manager' $propText)                          'affordable housing, property, LIHTC, leasing, capital needs'
Check 'IT text keeps plain title'      (& $pam 'Asset Manager' $itText)                            'keep'
Check 'IT words win over property'     (& $pam 'Asset Manager' ($propText + ' ' + $itText))        'keep'
Check 'one property word not enough'   (& $pam 'Asset Manager' 'Benefits include help for residents of our region. Manage the asset register.') 'keep'
Check 'affordable housing counts once' (& $pam 'Asset Manager' 'Our mission is affordable housing. You will track laptops.') 'keep'
Check 'no text, no verdict'            (& $pam 'Asset Manager' '')                                 'keep'
Check 'IT Asset Manager never judged'  (& $pam 'IT Asset Manager' $propText)                       'keep'
Check 'Software Asset Manager kept'    (& $pam 'Software Asset Manager' $propText)                 'keep'
Check 'ITAM title kept'                (& $pam 'ITAM Asset Management Lead' $propText)             'keep'
Check 'Hardware Asset Mgmt kept'       (& $pam 'Hardware Asset Management Analyst' $propText)      'keep'
Check 'non-asset title not judged'     (& $pam 'Property Systems Administrator' $propText)         'keep'
Check 'blank title safe'               (& $pam '' $propText)                                       'keep'
# The rule sits behind TitleProtect: the real-estate title still passes the title screen.
Check 'title screen still protects'    ((Test-TitleMatch 'Affordable Housing - Asset Manager').Reason) 'title protected: asset manager'

Write-Host "`n-- BRAND LICENSING: protected title, consumer-product job (added 2026-11-30) --"
$bl = { param($ti, $tx) $h = @(Test-BrandLicensing $ti $tx); if ($h.Count) { $h -join ', ' } else { 'keep' } }
$brandText = 'Act as key contact for licensees. Develop licensed products for retail and approve royalty reports with the brand management team.'
$swText    = 'Run software licence compliance and true-ups for Microsoft and Adobe agreements in Flexera.'
Check 'toys in title drops'             (& $bl 'Licensing Manager - Toys & Games' '')             'toys, games'
Check 'consumer products title drops'   (& $bl 'Consumer Products Licensing Manager' $swText)     'consumer products'
Check 'brand in title drops'            (& $bl 'Brand Licensing Coordinator' '')                 'brand'
Check 'brand text drops plain title'    (& $bl 'Licensing Manager' $brandText)                   'licensees, licensed products, royalties, brand licensing, retail'
Check 'software text keeps plain title' (& $bl 'Licensing Manager' $swText)                      'keep'
Check 'software words win'              (& $bl 'Licensing Manager' ($brandText + ' ' + $swText))  'keep'
Check 'one brand word not enough'       (& $bl 'Licensing Specialist' 'Support our retail stores with licence renewals.') 'keep'
Check 'no text, no verdict'             (& $bl 'Licensing Manager' '')                           'keep'
Check 'Software Licensing kept'         (& $bl 'Software Licensing Manager' $brandText)          'keep'
Check 'IT Licensing kept'               (& $bl 'IT Contracts & Licensing Specialist III' $brandText) 'keep'
Check 'SAM licensing kept'              (& $bl 'SAM Licensing Analyst' $brandText)               'keep'
Check 'non-licensing title not judged'  (& $bl 'Retail Systems Engineer' $brandText)             'keep'
Check 'blank title safe'                (& $bl '' $brandText)                                    'keep'
# The rule sits behind TitleProtect: the brand title still passes the title screen.
Check 'title screen still protects'     ((Test-TitleMatch 'Licensing Manager - Toys & Games').Reason) 'title protected: licens.*manager'

Write-Host "`n-- PAY FLOOR AND TRAVEL LIMIT (added 2026-12-15, 1.18.0) --"
Check 'pay top: hourly x 2080'           (Get-AnnualPayTop '$21.50 - $27.50 per hour')        57200
Check 'pay top: /Hr form'                (Get-AnnualPayTop '$18.00 - USD $21.00 /Hr')          43680
Check 'pay top: yearly'                  (Get-AnnualPayTop '$61,000-$72,000 per year')         72000
Check 'pay top: k figures'               (Get-AnnualPayTop '$70k to $150k')                    150000
Check 'pay top: no unit, hourly size'    (Get-AnnualPayTop '$21.40-$33.80')                    70304
Check 'pay top: no unit, yearly size'    (Get-AnnualPayTop '$74,000-$82,500')                  82500
Check 'pay top: monthly x 12'            (Get-AnnualPayTop '$6,000 - $7,000 per month')        84000
Check 'pay top: undecidable is 0'        (Get-AnnualPayTop '$1,500 - $2,000')                  0
Check 'pay top: monthly-sized, no unit'  (Get-AnnualPayTop '$8,500-$11,800')                   0
Check 'pay top: second figure without $' (Get-AnnualPayTop '$62,000-71,000')                   71000
Check 'pay top: blank is 0'              (Get-AnnualPayTop '')                                 0
Check 'floor: hourly band under drops'   (Test-PayFloor '$21.50 - $27.50 per hour' 75000)     'pay tops out at about $57,200 a year ($21.50 - $27.50 per hour), floor is $75,000'
Check 'floor: yearly band under drops'   ([bool](Test-PayFloor '$61,000-$72,000 per year' 75000)) $true
Check 'floor: band reaching it is kept'  (Test-PayFloor '$68,000-$76,500' 75000)              ''
Check 'floor: top exactly at floor kept' (Test-PayFloor '$65,000 - $75,000 per year' 75000)   ''
Check 'floor: unstated pay kept'         (Test-PayFloor '' 75000)                             ''
Check 'floor: undecidable pay kept'      (Test-PayFloor '$1,500 - $2,000' 75000)              ''
Check 'travel: up to 75% drops'          (Test-TravelLimit 'This is a contract-to-hire position with up to 75% travel.' 25) 'travel up to 75% stated, limit is 25%'
Check 'travel: travel up to 50% drops'   ([bool](Test-TravelLimit 'Travel up to 50% within the region.' 25)) $true
Check 'travel: range uses its top'       (Test-TravelLimit 'Approximately 10-20% travel may be required.' 15) 'travel up to 20% stated, limit is 15%'
Check 'travel: en dash range'            (Test-TravelLimit ("Approximately 10" + [char]0x2013 + "20% travel may be required.") 25) ''
Check 'travel: at the limit kept'        (Test-TravelLimit 'Travel: up to 25% of the time.' 25) ''
Check 'travel: no figure kept'           (Test-TravelLimit 'Occasional travel to customer sites.' 25) ''
Check 'travel: other percent ignored'    (Test-TravelLimit 'We match 401(k) at 100%. Travel is rare.' 25) ''
Check 'travel: blank text kept'          (Test-TravelLimit '' 25)                             ''
# The profile under test may set either key (a personal one usually does), so
# these run against a copy of it with the keys at known values (1.19.0).
$cfgKept = $Config
$Config = $cfgKept.Clone(); $Config['PayFloor'] = 0; $Config['TravelMax'] = 0
Check 'floor: off when not set'          (Test-PayFloor '$21.50 - $27.50 per hour')           ''
Check 'travel: off when not set'         (Test-TravelLimit 'up to 75% travel')                ''
$Config['PayFloor'] = 75000; $Config['TravelMax'] = 25
Check 'floor: read from the profile'     ([bool](Test-PayFloor '$21.50 - $27.50 per hour'))   $true
Check 'travel: read from the profile'    ([bool](Test-TravelLimit 'up to 75% travel'))        $true
$Config = $cfgKept

Write-Host "`n-- PROVIDER LICENSING: clinician and care-provider licensing (added 2026-12-15, 1.17.6) --"
$pl = { param($ti, $tx) $h = @(Test-ProviderLicensing $ti $tx); if ($h.Count) { $h -join ', ' } else { 'keep' } }
$careText = 'Support all licensing operations as we expand into new states and provider types. Track each clinician through state licensing boards, credentialing and payer enrollment.'
Check 'care text drops plain title'      (& $pl 'Licensing Senior Associate' $careText)               'provider network, clinicians, state licensing, credentialing, payers'
Check 'provider in title drops'          (& $pl 'Provider Licensing Specialist' '')                   'provider'
Check 'clinical in title drops'          (& $pl 'Clinical Licensing Coordinator' $swText)             'clinical'
Check 'software text keeps plain title'  (& $pl 'Licensing Senior Associate' $swText)                 'keep'
Check 'software words win'               (& $pl 'Licensing Analyst' ($careText + ' ' + $swText))      'keep'
Check 'one care word not enough'         (& $pl 'Licensing Analyst' 'Licences for our patients portal vendors.') 'keep'
Check 'no text, no verdict'              (& $pl 'Licensing Senior Associate' '')                     'keep'
Check 'Software Licensing kept'          (& $pl 'Software Licensing Analyst' $careText)               'keep'
Check 'IT Licensing kept'                (& $pl 'IT Contracts & Licensing Specialist III' $careText)  'keep'
Check 'non-licensing title not judged'   (& $pl 'Clinical Systems Analyst' $careText)                 'keep'
Check 'blank title safe'                 (& $pl '' $careText)                                         'keep'
# The bare 'licensing' include still lets the title through; the gate decides.
Check 'title screen still passes it'     ((Test-TitleMatch 'Licensing Senior Associate').Ok)          $true

Write-Host "`n-- APPLIED LIST: Sweeps\_applied.txt keys and URLs (added 2026-11-24) --"
$appLines = @(
    '# postings already applied to',
    '',
    'iCIMS|1234',
    'workday | R-5678   # trailing comment',
    'https://www.jobs.example.org/careers/9012-systems-engineer/?source=board&trid=abc',
    'Example Outfitters - Systems Engineer'
)
$app = Read-AppliedList $appLines
Check 'applied: keys read'            $app.Keys.Count                                    2
Check 'applied: URLs read'            $app.Urls.Count                                    1
Check 'applied: bad line reported'    (@($app.Bad) -join ';')                           'Example Outfitters - Systems Engineer'
Check 'applied: empty list is empty'  ((Read-AppliedList @()).Keys.Count)                0
Check 'URL: query and scheme dropped' (ConvertTo-AppliedUrl 'HTTPS://www.Jobs.Example.org/careers/9012-systems-engineer/?source=x#top') 'jobs.example.org/careers/9012-systems-engineer'
Check 'URL: blank is blank'           (ConvertTo-AppliedUrl '')                          ''
$pKey   = New-Posting -Source 'iCIMS'   -Company 'Example Co' -Title 'Systems Engineer' -Location 'Harborview, WM' -Url 'https://careers-example.icims.com/jobs/1234/job' -ReqId '1234'
$pCase  = New-Posting -Source 'Workday' -Company 'Example Co' -Title 'Systems Engineer' -Location 'Harborview, WM' -Url 'https://example.wd1.myworkdayjobs.com/x/job/R-5678' -ReqId 'R-5678'
$pUrl   = New-Posting -Source 'Greenhouse' -Company 'Example Co' -Title 'Systems Engineer' -Location 'Harborview, WM' -Url 'http://jobs.example.org/careers/9012-systems-engineer' -ReqId '9012'
$pOther = New-Posting -Source 'iCIMS'   -Company 'Example Co' -Title 'Systems Engineer' -Location 'Harborview, WM' -Url 'https://careers-example.icims.com/jobs/12345/job' -ReqId '12345'
$pSame  = New-Posting -Source 'Lever'   -Company 'Example Co' -Title 'Systems Engineer' -Location 'Harborview, WM' -Url 'https://jobs.lever.co/example/abc' -ReqId '1234'
Check 'applied: key matches'          (Test-AppliedPosting $pKey  $app)                  $true
Check 'applied: key case-blind'       (Test-AppliedPosting $pCase $app)                  $true
Check 'applied: URL matches'          (Test-AppliedPosting $pUrl  $app)                  $true
Check 'applied: longer id no match'   (Test-AppliedPosting $pOther $app)                 $false
Check 'applied: same id, other source' (Test-AppliedPosting $pSame $app)                 $false
Check 'applied: no list, no match'    (Test-AppliedPosting $pKey (Read-AppliedList @())) $false
Check 'applied: null list safe'       (Test-AppliedPosting $pKey $null)                  $false

Write-Host "`n-- SEEN STATE: a posting is known by its employer and its number (added 2026-12-26) --"
# Two employers with a posting X-1001 each: the second was hidden as already seen.
foreach ($c in @(@(@{ Provider = 'Workday'; Tenant = 'ExampleHealth'; Site = 'External' }, 'examplehealth'), @(@{ Provider = 'ADP'; Cid = 'AB-12'; CcId = '1' }, 'ab-12'),
                 @(@{ Provider = 'ADP'; MyJobs = 'ExampleCareers' }, 'examplecareers'), @(@{ Provider = 'iCIMS'; BaseUrl = 'https://Careers-Example.icims.com/' }, 'careers-example.icims.com'),
                 @(@{ Provider = 'UltiPro'; Tenant = 'EXA1000' }, 'exa1000'), @(@{ Provider = 'Dayforce'; Namespace = 'example' }, 'example'),
                 @(@{ Provider = 'SuccessFactors'; BaseUrl = 'https://jobs.energy.example.com' }, 'jobs.energy.example.com'), @(@{ Provider = 'Greenhouse'; Token = 'example' }, ''))) {
    Check "scope: $($c[0].Provider) $($c[1])" (Get-PostingScope $c[0]) $c[1]
}
$ssOf = { param($scope, $id) $p = New-Posting -Source 'ADP' -Company $scope -Title 'Clerk' -Location 'Harborview, WM' -Url "https://x.example.com/$scope/$id" -ReqId $id; $p.Scope = $scope; $p.Key = "ADP|$scope|$id"; $p }
$ssA = & $ssOf 'clinic' 'X-1001'; $ssB = & $ssOf 'museum' 'X-1001'; $ssC = & $ssOf 'clinic' 'X-1002'
$ssSeen = @{}
Check 'seen: a first run adds postings and marks'  (Add-SeenPosting @($ssA) $ssSeen @{} '2026-01-05-0900') 2
Check 'seen: the same posting is known'            (Test-SeenPosting $ssA $ssSeen @{}) $true
Check 'seen: same number, other employer is new'   (Test-SeenPosting $ssB $ssSeen @{}) $false
Check 'seen: marks are not counted as postings'    (Get-SeenCount $ssSeen) 1
$ssOld = @{ 'ADP|X-1001' = '2025-12-01-0900'; 'Greenhouse|7' = '2025-12-01-0900' }
Check 'seen: an old key still counts'              (Test-SeenPosting $ssA $ssOld @{}) $true
$ssShared = Get-SharedNumber @($ssA, $ssB, $ssC)
Check 'seen: shared numbers found'                 (@($ssShared.Keys) -join ',') 'ADP|X-1001'
Check 'seen: two sites of one employer do not share' (Get-SharedNumber @($ssA, (& $ssOf 'clinic' 'X-1001'))).Count 0
Check 'seen: an old key two employers share decides nothing' ('{0}|{1}' -f (Test-SeenPosting $ssA $ssOld $ssShared), (Test-SeenPosting $ssB $ssOld $ssShared)) 'False|False'
$null = Add-SeenPosting @($ssA, $ssC) $ssOld @{} '2026-01-05-0900'
Check 'seen: carried over with its first date'     ('{0}|{1}' -f $ssOld['ADP|clinic|X-1001'], $ssOld['ADP|clinic|X-1002']) '2025-12-01-0900|2026-01-05-0900'
Check 'seen: after that, old keys no longer count for this employer' (Test-SeenPosting (& $ssOf 'clinic' '9') (@{ 'ADP|9' = 'x' } + $ssOld) @{}) $false
Check 'seen: but still do for one not read yet'    (Test-SeenPosting $ssB $ssOld @{}) $true
Check 'seen: a provider with its own numbers is unchanged' (Test-SeenPosting (New-Posting -Source 'Greenhouse' -Company 'x' -Title 'Clerk' -Location '' -Url '' -ReqId '7') $ssOld @{}) $true
Check 'applied: Source|ReqId still matches with an employer in the key' (Test-AppliedPosting $ssA (Read-AppliedList 'ADP|X-1001')) $true

# 1.23.3: Dayforce employers list several postings under one requisition number.
$dkOf = { param($id, $req, $title = 'Clerk', $scope = 'example')
    $p = New-Posting -Source 'Dayforce' -Company 'Example' -Title $title -Location 'Harborview, WM' -Url "https://x.example.com/$id" -ReqId $req |
        Add-Member -NotePropertyName PostingId -NotePropertyValue $id -PassThru
    $p.Scope = $scope; $p.Key = Get-PostingKey $p; $p }
$dkA = & $dkOf '9001' '4402'; $dkB = & $dkOf '9002' '4402' 'Network Engineer'; $dkC = & $dkOf '9003' '4403'
Check 'dayforce key: the posting id, marked as one'  $dkA.Key 'Dayforce|example|id9001'
Check 'dayforce key: the number stays in ReqId'      $dkA.ReqId '4402'
Check 'dayforce key: other providers keep the number' (Get-PostingKey $ssA) 'ADP|clinic|X-1001'
Check 'dayforce key: no employer, no change'         (Get-PostingKey (New-Posting -Source 'Greenhouse' -Company 'x' -Title 'Clerk' -Location '' -Url '' -ReqId '7')) 'Greenhouse|7'
$dkSeen = @{}
$null = Add-SeenPosting @($dkA) $dkSeen @{} '2026-01-05-0900'
Check 'dayforce key: second posting under a seen number is new' ('{0}|{1}' -f (Test-SeenPosting $dkA $dkSeen @{}), (Test-SeenPosting $dkB $dkSeen @{})) 'True|False'
Check 'dayforce key: a posting id equal to an old number is new' (Test-SeenPosting (& $dkOf '4402' '77') (@{ 'Dayforce|example|4402' = 'x'; '_scope|Dayforce|example' = 'x' }) @{}) $false
Check 'dayforce key: neither mark is counted'        (Get-SeenCount $dkSeen) 1
# State from 1.23.1 names the employer; older state doesn't. Both carry over once.
$dk1 = @{ 'Dayforce|example|4403' = '2025-12-20-0900'; '_scope|Dayforce|example' = '2025-12-20-0900' }
$dk0 = @{ 'Dayforce|4403' = '2025-12-01-0900' }
foreach ($c in @(@($dk1, '1.23.1', '2025-12-20-0900'), @($dk0, 'older', '2025-12-01-0900'))) {
    Check "dayforce key: $($c[1]) state still counts"  (Test-SeenPosting $dkC $c[0] @{}) $true
    $null = Add-SeenPosting @($dkC) $c[0] @{} '2026-01-05-0900'
    Check "dayforce key: $($c[1]) state keeps its date" $c[0]['Dayforce|example|id9003'] $c[2]
    Check "dayforce key: $($c[1]) state counts only once" (Test-SeenPosting (& $dkOf '9009' '4403') $c[0] @{}) $false
}
$dkShared = Get-SharedNumber @($dkA, $dkB, $dkC)
Check 'dayforce key: a number two postings use decides nothing' ('{0}|{1}|{2}' -f (Test-SeenPosting $dkA @{ 'Dayforce|example|4402' = 'x' } $dkShared), (Test-SeenPosting $dkB @{ 'Dayforce|4402' = 'x' } $dkShared), (Test-SeenPosting $dkC @{ 'Dayforce|example|4403' = 'x' } $dkShared)) 'False|False|True'
# An employer that reposts a job every week keeps each copy listed: one is enough.
$dkWeek = foreach ($n in 1..3) { $p = & $dkOf "950$n" '4410'; $p.Posted = "2026-01-0$n"; $p }
$dkOther = @((& $dkOf '9510' '4410' 'Network Engineer'), (& $dkOf '9511' '4411'), (& $dkOf '9512' '4410' 'Clerk' 'second'))
$dkAll = @($dkWeek) + $dkOther
Check 'dayforce copies: two of three screened out'   (Add-RepeatScreen $dkAll $dkAll) 2
Check 'dayforce copies: the newest stays, and so do other titles, numbers and employers' (($dkAll | Where-Object { $_.Screen -ne 'out' } | ForEach-Object PostingId) -join ' ') '9503 9510 9511 9512'
$dkNext = & $dkOf '9504' '4410'
Check 'dayforce copies: next week''s copy of a seen one is out' ('{0}|{1}' -f (Add-RepeatScreen (@($dkWeek) + $dkNext) @($dkNext)), $dkNext.Screen) '1|out'
$dkBack = & $dkOf '9505' '4410'
Check 'dayforce copies: new again once the old ones are gone' ('{0}|{1}' -f (Add-RepeatScreen @($dkBack) @($dkBack)), $dkBack.Screen) '0|'
$dkTwin = @((& $dkOf '9520' '4420'), (& $dkOf '9520' '4420'))
Check 'dayforce copies: one posting on two boards is shown once' (Add-RepeatScreen $dkTwin $dkTwin) 1
$gh = 1..2 | ForEach-Object { New-Posting -Source 'Greenhouse' -Company 'x' -Title 'Clerk' -Location '' -Url '' -ReqId '7' }
Check 'copies: other providers are left alone'       (Add-RepeatScreen $gh $gh) 0
Check 'dayforce key: one posting on two boards is not shared' (Get-SharedNumber @($dkA, (& $dkOf '9001' '4402'))).Count 0

Write-Host "`n-- DEGREE SCREEN: drop / check / off for a degree with no equivalency clause (added 2026-11-23) --"
# Every case but the two profile ones passes -Mode, so the result does not depend on the profile under test.
Check 'hard + drop is out'         (Get-DegreeScreen 'hard' 'drop')          'out'
Check 'hard + check is check'      (Get-DegreeScreen 'hard' 'check')         'check'
Check 'hard + off is none'         (Get-DegreeScreen 'hard' 'off')           'none'
Check 'equivalency never drops'    (Get-DegreeScreen 'equivalency' 'drop')   'none'
Check 'no degree never drops'      (Get-DegreeScreen 'none' 'drop')          'none'
Check 'unknown never drops'        (Get-DegreeScreen 'unknown' 'drop')       'none'
Check 'blank flag never drops'     (Get-DegreeScreen '' 'drop')              'none'
# Read end to end: the flag from real-looking text, then the screen.
Check 'hard text + drop is out'    (Get-DegreeScreen (Get-DegreeFlag 'Required: Bachelor''s degree in Computer Science.') 'drop') 'out'
Check 'equivalent text + drop kept' (Get-DegreeScreen (Get-DegreeFlag 'Bachelor''s degree or equivalent experience.') 'drop') 'none'
Check 'default mode is check'      (& { Set-Variable -Name Config -Value @{}; Get-DegreeScreen 'hard' }) 'check'
Check 'profile drop is read'       (& { Set-Variable -Name Config -Value @{ DegreeScreen = 'drop' }; Get-DegreeScreen 'hard' }) 'out'

# A misspelt DegreeScreen value stops the run, as ClearanceScreen does.
$badDeg = Join-Path ([IO.Path]::GetTempPath()) ("jobsweep-baddeg-{0}.psd1" -f ([guid]::NewGuid().ToString('N')))
Set-Content -LiteralPath $badDeg -Value "@{ DegreeScreen = 'dorp' }" -Encoding utf8
$threw = $false; $msg = ''
try   { Merge-JobSweepProfile -Defaults $Config -ProfilePath @($badDeg) | Out-Null }
catch { $threw = $true; $msg = "$_" }
Remove-Item -LiteralPath $badDeg -Force -ErrorAction SilentlyContinue
Check 'bad DegreeScreen throws'     $threw                                   $true
Check 'error names the key'         ($msg -like "DegreeScreen must be*'dorp'*") $true
# A valid value is accepted, not treated as an unknown key.
$okDeg = Join-Path ([IO.Path]::GetTempPath()) ("jobsweep-okdeg-{0}.psd1" -f ([guid]::NewGuid().ToString('N')))
Set-Content -LiteralPath $okDeg -Value "@{ DegreeScreen = 'drop' }" -Encoding utf8
$okMerged = $null
try   { $okMerged = Merge-JobSweepProfile -Defaults $Config -ProfilePath @($okDeg) }
catch { Write-Verbose "valid DegreeScreen threw: $_" }
Remove-Item -LiteralPath $okDeg -Force -ErrorAction SilentlyContinue
Check 'DegreeScreen drop accepted'  ($null -ne $okMerged -and $okMerged.DegreeScreen -eq 'drop') $true

# ---- MALFORMED LOCATION IS NOT A SCREEN-OUT, added 2026-09-25 ------------
# iCIMS served a remote engineering req with the literal stub "US-". It is
# neither null nor whitespace, so it fell through to the out-of-scope return
# and a strong remote lead was screened out.
Check 'US- stub KEPT'          (Test-LocationMatch 'US-').Ok                              $true
Check 'US- carries check'      ((Test-LocationMatch 'US-').Check -like 'CHECK: the location*') $true
Check 'bare US KEPT'           (Test-LocationMatch 'US').Ok                               $true
Check 'bare USA KEPT'          (Test-LocationMatch 'USA').Ok                              $true
Check 'United States KEPT'     (Test-LocationMatch 'United States').Ok                    $true
Check 'US, punctuated KEPT'    (Test-LocationMatch 'U.S.').Ok                             $true
Check 'TBD KEPT'               (Test-LocationMatch 'TBD').Ok                              $true
Check 'Various KEPT'           (Test-LocationMatch 'Various').Ok                          $true
Check 'Nationwide KEPT'        (Test-LocationMatch 'Nationwide').Ok                       $true
# The blank branch is untouched and must still carry NO check.
Check 'blank still KEPT'       (Test-LocationMatch '').Ok                                 $true
Check 'blank carries no check' ([bool](Test-LocationMatch '').Check)                      $false
# A stub must not swallow a real location that happens to start with a country code.
Check 'US-DC- still DROPS'     (Test-LocationMatch 'US-DC-Washington').Ok                 $false
CheckGeo 'US-WM-Harborview KEPT'     (Test-LocationMatch 'US-WM-Harborview').Ok                    $true
Check 'US-TX-Austin DROPS'     (Test-LocationMatch 'US-TX-Austin').Ok                     $false
Check 'PaloAlto no stub check' ([bool](Test-LocationMatch 'Palo Alto, CA').Check)         $false
Check 'Harborview no stub check'  ([bool](Test-LocationMatch 'Harborview, WM').Check)           $false
# A non-US stub is still a stub, not an exclusion -- the body decides.
Check 'India NOT a stub'       (Test-LocationMatch 'Bengaluru, India').Ok                 $false

# ---- WORKDAY bulletFields MAPPING, added 2026-09-25 ----------------------
# An employer posted to twelve cities including one in scope. The tenant put the
# additional-locations list in bulletFields[0], the sweep wrote it into ReqId,
# and the req was scored on New York alone. Second loss of this employer's
# location list; the first was a WebFetch summary.
Check 'reqid REQ- form'        (Test-IsRequisitionId 'REQ-0000100001')                    $true
Check 'reqid JR form'          (Test-IsRequisitionId 'JR10001')                           $true
Check 'reqid R- form'          (Test-IsRequisitionId 'R-12345')                           $true
Check 'reqid year-seq form'    (Test-IsRequisitionId '2026-4572')                         $true
Check 'city is NOT a reqid'    (Test-IsRequisitionId 'Harborview, WM')                       $false
Check 'city list NOT a reqid'  (Test-IsRequisitionId 'Atlanta, GA | Harborview, WM')         $false
Check 'N Locations NOT a reqid' (Test-IsRequisitionId '12 Locations')                     $false
Check 'posted-ago NOT a reqid' (Test-IsRequisitionId '5 Days Ago')                        $false
Check 'time type NOT a reqid'  (Test-IsRequisitionId 'Full time')                         $false
Check 'bare city NOT a reqid'  (Test-IsRequisitionId 'New York')                          $false
Check 'empty NOT a reqid'      (Test-IsRequisitionId '')                                  $false

Check 'city,ST is a location'  (Test-LooksLikeLocationList 'Harborview, WM')                 $true
Check 'piped list is location' (Test-LooksLikeLocationList 'Atlanta, GA | Harborview, WM')   $true
Check 'N Locations is location' (Test-LooksLikeLocationList '12 Locations')               $true
Check 'Remote is location'     (Test-LooksLikeLocationList 'Remote')                      $true
Check 'reqid NOT a location'   (Test-LooksLikeLocationList 'REQ-0000100001')              $false
Check 'time type NOT location' (Test-LooksLikeLocationList 'Full time')                   $false

# The defect itself: the twelve-city bullet must reach Location, not ReqId.
$multi = Resolve-WorkdayBullets @('New York, NY | Boston, MA | Harborview, WM | Chicago, IL') 'New York, NY'
Check '12-city reqid clean'    ($multi.ReqId -like '*Harborview*')                           $false
Check '12-city city recovered' ($multi.Location -like '*Harborview, WM*')                    $true
Check '12-city to judgement'   (Test-LocationMatch $multi.Location).Ok                       $true
Check '12-city DROPPED before' (Test-LocationMatch 'New York, NY').Ok                        $false

# The ordinary single-location shape must be completely unchanged.
$one = Resolve-WorkdayBullets @('JR10001') 'Harborview, WM'
Check 'single reqid kept'      $one.ReqId                                                 'JR10001'
Check 'single location kept'   $one.Location                                              'Harborview, WM'

# Mixed bullets: take the id, fold the places, drop everything else.
$mix = Resolve-WorkdayBullets @('JR10001','Atlanta, GA | Harborview, WM','Full time','5 Days Ago') 'New York, NY'
Check 'mixed picks the reqid'  $mix.ReqId                                                 'JR10001'
Check 'mixed folds the places' $mix.Location                        'New York, NY | Atlanta, GA | Harborview, WM'
Check 'mixed drops the noise'  ($mix.Location -like '*Full time*')                        $false

# Nothing usable, and no duplication of a location the row already had.
$none = Resolve-WorkdayBullets @() 'Harborview, WM'
Check 'empty bullets no reqid' ([bool]$none.ReqId)                                        $false
Check 'empty bullets keep loc' $none.Location                                             'Harborview, WM'
$dup = Resolve-WorkdayBullets @('Harborview, WM') 'Harborview, WM'
Check 'no duplicated location' $dup.Location                                              'Harborview, WM'
$blank = Resolve-WorkdayBullets @('Fernhill, WM') ''
Check 'blank loc takes bullet' $blank.Location                                            'Fernhill, WM'
Check 'recovered loc screens'  (Test-LocationMatch $blank.Location).Ok                    $false

# ---- COMPLIANCE TITLE NEEDS IT CONTEXT, added 2026-09-30 -----------------
# 'compliance analyst', 'controls analyst' and '\bgrc\b' sit in TitleInclude
# because the family is sometimes in scope. They measured 2-for-2 noise, so the
# title now only keeps a posting ALIVE -- the description has to earn it. The
# gate runs in the post-detail re-screen loop, beside Test-PhysicalDemand.
Write-Host "`n-- COMPLIANCE TITLE: only the compliance keyword matched --"
Check 'plain Compliance Analyst'    (Test-ComplianceTitleOnly 'Compliance Analyst')              $true
Check 'Controls Analyst'            (Test-ComplianceTitleOnly 'Controls Analyst')                $true
Check 'GRC Analyst'                 (Test-ComplianceTitleOnly 'GRC Analyst')                     $true
Check 'Regulatory Compliance Anlyst'(Test-ComplianceTitleOnly 'Regulatory Compliance Analyst')   $true
Check 'blank title safe'            (Test-ComplianceTitleOnly '')                                $false
Check 'Systems Administrator'       (Test-ComplianceTitleOnly 'Systems Administrator')           $false

Write-Host "`n-- COMPLIANCE TITLE: the title itself can carry the context --"
# TitleInclude has no bare 'IT' pattern, only 'it audit', 'it analyst' and
# siblings, so without reading the title for IT context these were dropped.
# This is the defect the fixtures caught on 2026-09-30 before it shipped.
Check 'IT Compliance Analyst'       (Test-ComplianceTitleOnly 'IT Compliance Analyst')           $false
Check 'InfoSec Compliance Analyst'  (Test-ComplianceTitleOnly 'Information Security Compliance Analyst') $false
Check 'Identity and Compliance'     (Test-ComplianceTitleOnly 'Identity and Compliance Analyst') $false
Check 'Cyber GRC Analyst'           (Test-ComplianceTitleOnly 'Cyber GRC Analyst')               $false

Write-Host "`n-- IT CONTEXT: one signal is enough, unlike the developer test --"
$finreg = 'Monitor adherence to lending regulations, prepare filings for the Consumer Financial Protection Bureau, and maintain the policy library.'
$itreq  = 'Perform quarterly access reviews across Active Directory and Azure, and track NIST 800-171 control evidence for the annual assessment.'
$pharma = 'Pharmacovigilance submissions, labelling review and adverse event reporting.'
Check 'financial body has none'     (@(Test-ItContext $finreg).Count)                            0
Check 'pharma body has none'        (@(Test-ItContext $pharma).Count)                            0
Check 'IT body has signals'         ([bool](@(Test-ItContext $itreq).Count -gt 0))               $true
Check 'blank body safe'             (@(Test-ItContext '').Count)                                 0
Check 'NIST detected'               ([bool](@(Test-ItContext $itreq) -contains 'NIST'))          $true

Write-Host "`n-- THE GATE AS THE RE-SCREEN LOOP APPLIES IT --"
# out = compliance-only title AND a body with no IT context.
Check 'finreg compliance DROPS'  ([bool]((Test-ComplianceTitleOnly 'Compliance Analyst') -and @(Test-ItContext $finreg).Count -eq 0))  $true
Check 'IT-bodied compliance KEPT'([bool]((Test-ComplianceTitleOnly 'Compliance Analyst') -and @(Test-ItContext $itreq).Count -eq 0))   $false
Check 'IT-titled never gated'    (Test-ComplianceTitleOnly 'IT Compliance Analyst')                                                    $false


# ---- LEVEL AND HARDWARE EXCLUSIONS, added 2026-10-01 ---------------------
# Microsoft's "Principal Hardware Systems Engineer" reached the candidate list
# on 'systems engineer' and had to be declined by hand on three gates at once.
Write-Host "`n-- LEVEL: Principal and above are excluded by the profile --"
Check 'Principal HW Sys Eng DROPS' (Test-TitleMatch 'Principal Hardware Systems Engineer').Ok   $false
Check 'Principal SW Eng DROPS'     (Test-TitleMatch 'Principal Software Engineer').Ok           $false
Check 'Principal SysAdmin DROPS'   (Test-TitleMatch 'Principal Systems Administrator').Ok       $false
Check 'Distinguished Eng DROPS'    (Test-TitleMatch 'Distinguished Engineer').Ok                $false
Check 'Technical Fellow DROPS'     (Test-TitleMatch 'Technical Fellow').Ok                      $false
# The level words must not catch the tiers the profile DOES want.
Check 'Senior Sys Eng still KEPT'  (Test-TitleMatch 'Senior Systems Engineer').Ok               $true
Check 'Staff Sys Admin still KEPT' (Test-TitleMatch 'Staff Systems Administrator').Ok           $true
Check 'Lead Endpoint Eng KEPT'     (Test-TitleMatch 'Lead Endpoint Engineer').Ok                $true

Write-Host "`n-- HARDWARE: engineering senses only, asset management untouched --"
Check 'Hardware Engineer DROPS'    (Test-TitleMatch 'Hardware Engineer').Ok                      $false
Check 'Firmware Engineer DROPS'    (Test-TitleMatch 'Firmware Engineer II').Ok                   $false
Check 'Hardware Design Eng DROPS'  (Test-TitleMatch 'Hardware Design Engineer').Ok               $false
# TitleProtect runs first, so the asset-management senses survive. These are real
# real titles in the target family and must never die on 'hardware'.
Check 'HW Asset Mgmt KEPT'         (Test-TitleMatch 'Hardware Asset Management Technical Developer').Ok $true
Check 'IT Asset Manager KEPT'      (Test-TitleMatch 'IT Hardware Asset Manager').Ok              $true
# "Hardware Deployment Engineer" drops, but on 'title did not match any target
# keyword' rather than on the hardware rule -- there is no 'deployment' pattern in
# TitleInclude. The drop is right either way: field hardware deployment is the
# family the physical-demand screen excludes, so dropping it at the title stage is
# cheaper than a detail fetch that reaches the same answer.
Check 'HW Deployment Eng DROPS'    (Test-TitleMatch 'Hardware Deployment Engineer').Ok           $false
Check 'and not via the HW rule'    (Test-TitleMatch 'Hardware Deployment Engineer').Reason       'title did not match any target keyword'

Write-Host "`n-- STARTUP: a profile error reports itself, not 'Write-Log is not recognized' (added 2026-10-20) --"
# Script functions exist only once execution reaches them, and the trap in MAIN
# covers the whole script. If the merge throws before Write-Log is defined, the
# trap's own Write-Log call fails and the real error is lost. Checked from the AST
# so the suite stays free of network, state and output files.
$writeLogDef = @($ast.FindAll({ param($n)
    $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Write-Log' }, $true))
$mergeCall = @($ast.FindAll({ param($n)
    $n -is [System.Management.Automation.Language.CommandAst] -and
    $n.GetCommandName() -eq 'Merge-JobSweepProfile' }, $true))
Check 'Write-Log defined once'           $writeLogDef.Count 1
Check 'collector calls the merge once'   $mergeCall.Count   1
if ($writeLogDef.Count -eq 1 -and $mergeCall.Count -eq 1) {
    Check 'Write-Log defined before merge' ($writeLogDef[0].Extent.StartOffset -lt $mergeCall[0].Extent.StartOffset) $true
    $p = $mergeCall[0].Parent; $inTry = $false
    while ($p) { if ($p -is [System.Management.Automation.Language.TryStatementAst]) { $inTry = $true; break }; $p = $p.Parent }
    Check 'merge runs inside a try'        $inTry $true
}

# ---- APPLICATION ANALYST, added 2026-11-09 ------------------------------
Write-Host "`n-- TITLE: application analyst is a target title --"
Check 'Application Analyst III KEPT'  (Test-TitleMatch 'Application Analyst III').Ok             $true
Check 'Applications Analyst 2 KEPT'   (Test-TitleMatch 'Applications Analyst 2').Ok              $true
Check 'Enterprise App Analyst KEPT'   (Test-TitleMatch 'Enterprise Application Analyst III').Ok  $true

# ---- SYSTEMS AND NETWORK ADMINISTRATOR, added 2026-12-08 ----------------
# "and Network" split 'systems administrator', so the title matched nothing.
Write-Host "`n-- TITLE: systems and network administrator is a target title --"
Check 'Systems and Network Admin KEPT'  (Test-TitleMatch 'Systems and Network Administrator').Ok  $true
Check 'Network & Systems Admin KEPT'    (Test-TitleMatch 'Network & Systems Admin').Ok           $true
Check 'System/Network Admin KEPT'       (Test-TitleMatch 'System/Network Admin').Ok               $true
Check 'Systems and Network Admin reason' (Test-TitleMatch 'Systems and Network Administrator').Reason 'title matched: \bsystems?\s*(and|&|/)\s*networks?\s+admin(istrat|\b)'
Check 'Water Systems and Network Planner dropped' (Test-TitleMatch 'Water Systems and Network Planner').Ok $false

# ---- BUILDING ENGINEERING, added 2026-12-08 ------------------------------
# A structural engineer for data center buildings matched 'infrastructure'.
Write-Host "`n-- TITLE: building engineering is not IT --"
$bx = 'title excluded: \b(structural|civil|mechanical|geotechnical)\s+(engineer|design)'
Check 'Structural Engineer DC dropped'  (Test-TitleMatch 'Structural Engineer, Data Center Infrastructure').Reason $bx
Check 'Civil Engineer infra dropped'    (Test-TitleMatch 'Civil Engineer: Site Infrastructure').Reason            $bx
Check 'Mechanical Design Engineer dropped' (Test-TitleMatch 'Data Center Mechanical Design Engineer').Reason     $bx
Check 'Infrastructure Engineer KEPT'    (Test-TitleMatch 'Infrastructure Engineer').Ok                            $true
Check 'Data Center Technician KEPT'     (Test-TitleMatch 'Data Center Infrastructure Technician').Ok              $true

# ---- ONE BAD ROW MUST NOT LOSE A SOURCE, added 2026-11-09 ----------------
# A Workday tenant served a first-page row with no title. The bare $j.title threw
# under StrictMode and the whole tenant (~155 postings) was lost for the run. The
# provider functions run here against a fake Invoke-Json, so the real loop is tested.
Write-Host "`n-- ROW GUARDS: a row missing a field is skipped and counted, the rest kept --"
$script:testLog = @()
function Write-Log {
    # The analyzer lists a Write-Log cmdlet for PowerShell 6.1 on Windows; the
    # collector carries the same suppression on its own Write-Log.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the collector''s own Write-Log; records lines instead of printing them.')]
    param([string]$Message, [string]$Level = 'INFO')
    $script:testLog += "[$Level] $Message"
}
$script:Throttle = 0
Set-Variable -Name WorkdayMaxPostings -Value 2000   # read by Get-WorkdayJobs through dynamic scope
$script:wdRows = @(
    [pscustomobject]@{ title = 'Systems Administrator'; externalPath = '/job/Harborview/Systems-Administrator_R1'; locationsText = 'Harborview, WM'; postedOn = 'Posted Today'; bulletFields = @('R1') }
    [pscustomobject]@{ externalPath = '/job/Harborview/Untitled_R2'; locationsText = 'Harborview, WM' }
    [pscustomobject]@{ title = 'Endpoint Engineer'; externalPath = '/job/Brookfield/Endpoint-Engineer_R3'; bulletFields = @('R3') }
)
# Only -Uri is declared; the other named arguments the providers pass land in $args.
function Invoke-Json { param([string]$Uri)
    if ($Uri -like '*/wday/cxs/*') { return [pscustomobject]@{ total = 3; jobPostings = $script:wdRows } }
    if ($Uri -like '*greenhouse*') { return [pscustomobject]@{ jobs = @([pscustomobject]@{ title = 'IT Analyst'; id = 1; absolute_url = 'https://example.test/1'; updated_at = '2026-11-09' }; [pscustomobject]@{ id = 2 }) } }
    if ($Uri -like '*lever*')      { return @([pscustomobject]@{ text = 'Help Desk Lead'; id = 'a'; hostedUrl = 'https://example.test/a'; createdAt = 1 }; [pscustomobject]@{ id = 'b' }) }
    throw "unexpected URI $Uri"
}
$wd = @(Get-WorkdayJobs @{ Company = 'Example Health'; WdHost = 'https://examplehealth.wd1.myworkdayjobs.com'; Tenant = 'examplehealth'; Site = 'External' })
Check 'Workday keeps rows around a titleless one' (($wd | ForEach-Object Title) -join ', ') 'Systems Administrator, Endpoint Engineer'
Check 'Workday counts the skipped row'       (@($script:testLog | Where-Object { $_ -like '*skipped 1 with no title*' }).Count) 1
Check 'Workday: skipped row is not a shortfall' (@($script:testLog | Where-Object { $_ -like '*UNDER-COLLECTED*' }).Count) 0
$gh = @(Get-GreenhouseJobs @{ Company = 'Example Biotech'; Token = 'example-biotech' })
Check 'Greenhouse skips a titleless row'      (($gh | ForEach-Object Title) -join ', ') 'IT Analyst'
Check 'Greenhouse posted as a date'          $gh[0].Posted '2026-11-09'
$lv = @(Get-LeverJobs @{ Company = 'Example Fintech'; Token = 'example-fintech' })
Check 'Lever skips a titleless row'           (($lv | ForEach-Object Title) -join ', ') 'Help Desk Lead'
Remove-Item Function:\Invoke-Json

# ---- RIPPLING, added 2026-11-10 (1.7.0) ------------------------------------
# Fictional board shapes. v2 is paged and grouped by posting; v1 repeats a
# posting once per location under the same uuid. The fake API serves both.
Write-Host "`n-- RIPPLING: v2 paging, v1 failover, one posting per id, detail and pay --"
$script:ripCalls = @()
$script:ripV2Fails = $false
$script:ripV2 = @(
    [pscustomobject]@{ totalPages = 2; items = @(
        [pscustomobject]@{ id = 'r-1'; name = 'Systems Administrator'; url = 'https://ats.rippling.com/example-robotics/jobs/r-1'
            locations = @([pscustomobject]@{ name = 'Harborview, Westmark'; city = 'Harborview'; stateCode = 'WM'; workplaceType = 'HYBRID' },
                          [pscustomobject]@{ name = 'Brookfield, Westmark'; city = 'Brookfield'; stateCode = 'WM'; workplaceType = 'ON_SITE' }) }
        [pscustomobject]@{ id = 'r-2'; name = ''; locations = @() }) }
    [pscustomobject]@{ totalPages = 2; items = @(
        [pscustomobject]@{ id = 'r-3'; name = 'IT Support Specialist'
            locations = @([pscustomobject]@{ name = 'United States'; workplaceType = 'REMOTE' }) }) }
)
$script:ripV1 = @(
    [pscustomobject]@{ uuid = 'r-1'; name = 'Systems Administrator'; url = 'https://ats.rippling.com/example-robotics/jobs/r-1'; workLocation = [pscustomobject]@{ label = 'Harborview, WM' } }
    [pscustomobject]@{ uuid = 'r-1'; name = 'Systems Administrator'; url = 'https://ats.rippling.com/example-robotics/jobs/r-1'; workLocation = [pscustomobject]@{ label = 'Brookfield, WM' } }
    [pscustomobject]@{ uuid = 'r-3'; name = 'IT Support Specialist'; workLocation = [pscustomobject]@{ label = 'Remote (Westmark)' } }
)
function Invoke-Json { param([string]$Uri)
    $script:ripCalls += $Uri
    if ($Uri -like '*/v2/board/*') {
        if ($script:ripV2Fails) { throw 'HTTP 500 from the fake v2 list' }
        $pg = [int]([regex]::Match($Uri, 'page=(\d+)').Groups[1].Value)
        return $script:ripV2[$pg]
    }
    if ($Uri -like '*/v1/board/*/jobs/r-1') {
        return [pscustomobject]@{ createdOn = '2026-11-02T09:15:00.123456-08:00'
            description = [pscustomobject]@{ role = '<p>Run <b>Intune</b> and Entra ID.</p>'; company = '<p>Example Robotics builds things.</p>' }
            payRangeDetails = @([pscustomobject]@{ location = 'Harborview'; currency = 'USD'; frequency = 'YEAR'; rangeStart = 80000.0; rangeEnd = 95000.0; isRemote = $false },
                                [pscustomobject]@{ location = 'Brookfield'; currency = 'USD'; frequency = 'YEAR'; rangeStart = 76000.0; rangeEnd = 90000.0; isRemote = $false }) }
    }
    if ($Uri -like '*/v1/board/*/jobs/r-3') { throw 'HTTP 404 from the fake detail' }
    if ($Uri -like '*/v1/board/*/jobs')     { return $script:ripV1 }
    throw "unexpected URI $Uri"
}
$ripSrc = @{ Company = 'Example Robotics'; Board = 'example-robotics' }
$rp = @(Get-RipplingJobs $ripSrc)
Check 'Rippling v2: both pages read'          (@($script:ripCalls | Where-Object { $_ -like '*/v2/*' }).Count) 2
Check 'Rippling v2: titleless row skipped'    (($rp | ForEach-Object Title) -join ', ') 'Systems Administrator, IT Support Specialist'
Check 'Rippling v2: skipped row counted'      (@($script:testLog | Where-Object { $_ -like '*Rippling Example Robotics: skipped 1 row*' }).Count) 1
Check 'Rippling v2: locations joined'         $rp[0].Location 'Harborview, WM | Brookfield, WM'
Check 'Rippling v2: remote location'          $rp[1].Location 'Remote | United States'
Check 'Rippling v2: remote passes screen'     (Test-LocationMatch $rp[1].Location).Ok $true
Check 'Rippling: url built when missing'      $rp[1].Url 'https://ats.rippling.com/example-robotics/jobs/r-3'
Check 'Rippling: key by id'                   $rp[0].Key 'Rippling|r-1'
Check 'Rippling: detail path'                 $rp[0].DetailPath 'https://api.rippling.com/platform/api/ats/v1/board/example-robotics/jobs/r-1'
Check 'Rippling: no text before detail'       $rp[0].Content ''

Add-RipplingDetail $rp[0]
Check 'Rippling detail: role text first'      ($rp[0].Content -like 'Run Intune and Entra ID.*Example Robotics builds things.') $true
Check 'Rippling detail: pay across tiers'     $rp[0].Pay '$76,000 - $95,000'
Check 'Rippling detail: posted date'          ($rp[0].Posted -like '2026-11-0*') $true
Check 'Rippling detail: date only (1.17.5)'   $rp[0].Posted '2026-11-02'
Add-RipplingDetail $rp[1]
Check 'Rippling detail: failure is a warning' (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like '*detail fetch failed for Example Robotics / IT Support Specialist*' }).Count) 1
Check 'Rippling detail: failure keeps row'    $rp[1].Title 'IT Support Specialist'

$script:ripV2Fails = $true; $script:ripCalls = @()
$rv1 = @(Get-RipplingJobs $ripSrc)
Check 'Rippling failover: v1 list used'       (@($script:ripCalls | Where-Object { $_ -like '*/v1/board/example-robotics/jobs' }).Count) 1
Check 'Rippling failover: logged as WARN'     (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like '*v2 list failed*trying the v1 list' }).Count) 1
Check 'Rippling v1: one posting per uuid'     $rv1.Count 2
Check 'Rippling v1: locations joined'         $rv1[0].Location 'Harborview, WM | Brookfield, WM'
Remove-Item Function:\Invoke-Json, Function:\Write-Log

Check 'Rippling: no second Remote'      (@(Merge-RipplingRow @(@{ Id = 'x'; Title = 'A'; Url = ''; Locations = @('Remote (United States)'); Remote = $true }))[0].Location) 'Remote (United States)'
Check 'Rippling item: v1 uuid read'      (ConvertFrom-RipplingListItem ([pscustomobject]@{ uuid = 'u'; name = 'Analyst' })).Id 'u'
Check 'Rippling item: no id is null'     ($null -eq (ConvertFrom-RipplingListItem ([pscustomobject]@{ name = 'Analyst' }))) $true
Check 'Rippling item: city without state' (ConvertFrom-RipplingListItem ([pscustomobject]@{ id = 'x'; name = 'A'; locations = @([pscustomobject]@{ name = 'Westmark'; city = 'Harborview' }) })).Locations[0] 'Westmark'
$rr = { param($a, $b, $f, $c) [pscustomobject]@{ rangeStart = $a; rangeEnd = $b; frequency = $f; currency = $c } }
Check 'Rippling pay: one range'          (Get-RipplingPay @(& $rr 70000.0 90000.0 'YEAR' 'USD')) '$70,000 - $90,000'
Check 'Rippling pay: hourly'             (Get-RipplingPay @(& $rr 24.5 31.0 'HOUR' 'USD')) '$24.50 - $31.00 per hour'
Check 'Rippling pay: other currency'     (Get-RipplingPay @(& $rr 60000.0 70000.0 'YEAR' 'CAD')) 'CAD 60,000 - CAD 70,000'
Check 'Rippling pay: mixed units, first kind' (Get-RipplingPay @((& $rr 80000.0 90000.0 'YEAR' 'USD'), (& $rr 30.0 40.0 'HOUR' 'USD'))) '$80,000 - $90,000'
Check 'Rippling pay: end below start'    (Get-RipplingPay @(& $rr 90000.0 80000.0 'YEAR' 'USD')) ''
Check 'Rippling pay: zero'               (Get-RipplingPay @(& $rr 0.0 0.0 'YEAR' 'USD')) ''
Check 'Rippling pay: missing end'        (Get-RipplingPay @([pscustomobject]@{ rangeStart = 50000.0; currency = 'USD'; frequency = 'YEAR' })) ''
Check 'Rippling pay: empty list'         (Get-RipplingPay @()) ''
Check 'Rippling pay: null'               (Get-RipplingPay $null) ''
Check 'ISO text from a DateTime'         (ConvertTo-IsoText ([datetime]::new(2026, 11, 2, 17, 15, 0, [DateTimeKind]::Utc))) '2026-11-02T17:15:00Z'
Check 'ISO text from a string'           (ConvertTo-IsoText '2026-11-02T09:15:00-08:00') '2026-11-02T09:15:00-08:00'

# ---- PAYLOCITY, added 2026-11-13 (1.8.0) ----------------------------------
# Fictional board and posting pages in the shape recruiting.paylocity.com serves:
# the list as JSON in window.pageData (its descriptions carry semicolons, so the
# match must end at ";" plus a line break), the full text and the employer's
# Salary Description only on each posting's own page.
Write-Host "`n-- PAYLOCITY: board pageData, detail sections, pay from Salary Description --"
$plcBoard = @'
<html><head><script>var other = { a: 1 };
</script></head><body><div id="app"></div>
<script>
    window.pageData = {"ModuleTitle":"Example Clinic","Jobs":[
      {"JobId":9000101,"JobTitle":"Endpoint Systems Administrator","LocationName":"REMOTE WORKER","PublishedDate":"2026-10-20T09:34:26-07:00","Description":"We support clinics; you support us","IsInternal":false,"IsRemote":true,"JobLocation":{"City":null,"State":null,"Country":"USA"}},
      {"JobId":9000102,"JobTitle":"IT Support Specialist","LocationName":"Harborview Office","PublishedDate":"2026-11-01T08:00:00-07:00","IsInternal":false,"IsRemote":false,"JobLocation":{"City":"Harborview","State":"WM","Country":"USA"}},
      {"JobId":9000103,"JobTitle":"Network Analyst","LocationName":"Brookfield Campus","IsInternal":false,"IsRemote":true,"JobLocation":{"City":"Brookfield","State":"WM"}},
      {"JobId":9000104,"JobTitle":"Help Desk Lead","LocationName":"Main Office","IsInternal":true,"IsRemote":false,"JobLocation":{"City":"Harborview","State":"WM"}},
      {"JobId":9000105,"JobTitle":"","LocationName":"Main Office","IsInternal":false},
      {"JobId":9000106,"JobTitle":"Systems Engineer","LocationName":"Millbrook Site","IsInternal":false,"IsRemote":false,"JobLocation":null}
    ]};
    window.other = 2;
</script></body></html>
'@
$plcDetail = @'
<div class="job-preview-details">
  <div class="vertical-padding">
    <div class="job-listing-header">Job Type</div>
    <div>Full-time</div>
  </div>
  <div class="job-listing-header">Description</div>
  <div><p>Run <strong>Intune</strong> and Autopilot; keep endpoints healthy.</p><ul><li>Entra ID</li></ul></div>
  <div class="job-listing-header">Requirements</div>
  <div data-bind="html: Job.Requirements"><p>2+ years of endpoint support.</p></div>
  <div class="job-listing-header">Salary Description</div>
  <div>$80,000 - $92,000</div>
  <div style="padding-top: 10px;"><p>Notice: a $5,000 sign-on bonus is not base pay.</p></div>
</div>
<div class="preview-bottom-apply-btn"><a href="/Recruiting/Jobs/Apply/9000101">Apply</a></div>
'@
$pd = Get-PaylocityPageData $plcBoard
Check 'Paylocity pageData read'             (@($pd.Jobs).Count) 6
Check 'Paylocity pageData ends at ;newline' $pd.ModuleTitle 'Example Clinic'
Check 'Paylocity no pageData is null'       ($null -eq (Get-PaylocityPageData '<html>no data</html>')) $true
$pj = @(@($pd.Jobs) | ForEach-Object { ConvertFrom-PaylocityJob $_ })
Check 'Paylocity remote label only'         $pj[0].Location 'Remote'
Check 'Paylocity city and state'            $pj[1].Location 'Harborview, WM'
Check 'Paylocity remote plus city'          $pj[2].Location 'Remote | Brookfield, WM'
Check 'Paylocity internal flagged'          $pj[3].Internal $true
Check 'Paylocity no title is null'          ($null -eq $pj[4]) $true
Check 'Paylocity site label fallback'       $pj[5].Location 'Millbrook Site'
Check 'Paylocity posted kept as ISO'        ($pj[0].Posted -like '2026-10-20T*') $true
Check 'Paylocity id is text'                $pj[0].Id '9000101'

$pdt = ConvertFrom-PaylocityDetail $plcDetail
Check 'Paylocity detail: description first' ($pdt.Content -like 'Run Intune and Autopilot; keep endpoints healthy.*2+ years of endpoint support.') $true
Check 'Paylocity detail: salary block only' $pdt.Salary '$80,000 - $92,000'
Check 'Paylocity detail: job type'          $pdt.JobType 'Full-time'
Check 'Paylocity detail: notice left out'   ($pdt.Content -like '*sign-on*') $false
$pdn = ConvertFrom-PaylocityDetail '<div class="job-listing-header">Description</div><div>Hourly role.</div>'
Check 'Paylocity detail: no salary section' $pdn.Salary ''
Check 'Paylocity detail: empty page'        (ConvertFrom-PaylocityDetail '').Content ''

$script:testLog = @()
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the collector''s own Write-Log; records lines instead of printing them.')]
    param([string]$Message, [string]$Level = 'INFO')
    $script:testLog += "[$Level] $Message"
}
$script:plcNoData = $false
function Invoke-Html { param([string]$Uri)
    if ($Uri -like '*/recruiting/jobs/All/*') { if ($script:plcNoData) { return '<html>maintenance</html>' } else { return $plcBoard } }
    if ($Uri -like '*/Recruiting/Jobs/Details/9000101') { return $plcDetail }
    if ($Uri -like '*/Recruiting/Jobs/Details/9000102') { return '<div class="job-listing-header">Description</div><div>Desk support. Pay is $24.00 - $28.00 per hour.</div>' }
    throw "HTTP 404 from the fake detail $Uri"
}
$plcSrc = @{ Company = 'Example Clinic'; BoardId = '00000000-0000-0000-0000-0000000000aa' }
$pl = @(Get-PaylocityJobs $plcSrc)
Check 'Paylocity: internal and titleless left out' (($pl | ForEach-Object Title) -join ', ') 'Endpoint Systems Administrator, IT Support Specialist, Network Analyst, Systems Engineer'
Check 'Paylocity: titleless row counted'     (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like '*Paylocity Example Clinic: skipped 1 row*' }).Count) 1
Check 'Paylocity: internal noted in log'     (@($script:testLog | Where-Object { $_ -like '*1 internal-only posting(s) left out*' }).Count) 1
Check 'Paylocity: key by job id'             $pl[0].Key 'Paylocity|9000101'
Check 'Paylocity: url is the posting page'   $pl[0].Url 'https://recruiting.paylocity.com/Recruiting/Jobs/Details/9000101'
Check 'Paylocity: no text before detail'     $pl[0].Content ''
$plH = @(Get-PaylocityJobs @{ Company = 'Example Clinic'; BoardId = '00000000-0000-0000-0000-0000000000aa'; PlcHost = 'https://2000recruiting.paylocity.com/' })
Check 'Paylocity: PlcHost used'              $plH[0].DetailPath 'https://2000recruiting.paylocity.com/Recruiting/Jobs/Details/9000101'
Add-PaylocityDetail $pl[0]
Check 'Paylocity detail: pay from Salary Description' $pl[0].Pay '$80,000 - $92,000'
Check 'Paylocity detail: content filled'     ($pl[0].Content -like 'Run Intune*') $true
Add-PaylocityDetail $pl[1]
Check 'Paylocity detail: pay from text'      ($pl[1].Pay -like '*24*28*') $true
Add-PaylocityDetail $pl[2]
Check 'Paylocity detail: failure is a warning' (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like '*detail fetch failed for Example Clinic / Network Analyst*' }).Count) 1
Check 'Paylocity detail: failure keeps row'  $pl[2].Title 'Network Analyst'
$script:plcNoData = $true
$plcErr = ''
try { $null = Get-PaylocityJobs $plcSrc } catch { $plcErr = $_.Exception.Message }
Check 'Paylocity: missing pageData is an error, not a quiet week' ($plcErr -like '*no window.pageData*') $true
Remove-Item Function:\Invoke-Html, Function:\Write-Log

# ---- MICROSOFT RETRY PASS, added 2026-11-16 (1.8.1) ----------------------
# On 16 Nov 2026 two Microsoft queries ran out of 429 retries part-way and their
# tail was lost. The fake API here fails a page on demand; the retry pass must
# pick the query up from the row where it stopped, without repeating rows.
Write-Host "`n-- MICROSOFT: a query that runs out of retries is queued and resumed --"
$script:testLog = @()
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the collector''s own Write-Log; records lines instead of printing them.')]
    param([string]$Message, [string]$Level = 'INFO')
    $script:testLog += "[$Level] $Message"
}
$script:Throttle = 0
Set-Variable -Name PolitenessMs -Value 0   # read by Invoke-MicrosoftRetryPass through dynamic scope
Set-Variable -Name MaxPerQuery -Value 60   # read by Get-MicrosoftQuery through dynamic scope
$script:msFailAt = @{}    # "query|start" -> remaining failures
$script:msCalls  = @()
function Invoke-Json { param([string]$Uri)
    $script:msCalls += $Uri
    $q  = [uri]::UnescapeDataString([regex]::Match($Uri, 'query=([^&]+)').Groups[1].Value)
    $st = [int]([regex]::Match($Uri, 'start=(\d+)').Groups[1].Value)
    $k  = "$q|$st"
    if ($script:msFailAt.ContainsKey($k) -and $script:msFailAt[$k] -gt 0) {
        $script:msFailAt[$k]--
        throw 'Response status code does not indicate success: 429 (Too Many Requests).'
    }
    if ($st -ge 30) { return [pscustomobject]@{ data = [pscustomobject]@{ positions = @() } } }
    $rows = @(0..9 | ForEach-Object {
        $n = $st + $_
        [pscustomobject]@{ id = "$q-p$n"; atsJobId = "$q-$n"; name = "Systems Engineer $n"; positionUrl = "/careers/job/$n"; locations = @('Harborview, Westmark') } })
    return [pscustomobject]@{ data = [pscustomobject]@{ positions = $rows } }
}
$msSrc = @{ Company = 'Example Corp'; Queries = @('systems', 'endpoint'); Locations = @('Westmark'); ThrottleMs = 0; RetryCoolOffSec = 1 }

$script:MicrosoftRetry = @()
$script:msFailAt = @{ 'systems|10' = 5 }
$ms = @(Get-MicrosoftJobs $msSrc)
Check 'Microsoft: rows before the failure kept'   (@($ms | Where-Object { $_.ReqId -like 'systems-*' }).Count) 10
Check 'Microsoft: other query unaffected'         (@($ms | Where-Object { $_.ReqId -like 'endpoint-*' }).Count) 30
Check 'Microsoft: failed query queued'            @($script:MicrosoftRetry).Count 1
Check 'Microsoft: queued at the row it stopped'   $script:MicrosoftRetry[0].StartAt 10
Check 'Microsoft: queue noted in the log'         (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like "*'systems' (Westmark) stopped at 10 rows*queued for a retry*" }).Count) 1

$script:msFailAt = @{}
$script:msCalls  = @()
$msR = @(Invoke-MicrosoftRetryPass $script:MicrosoftRetry)
Check 'Retry pass: resumes at start=10'           ($script:msCalls[0] -like '*query=systems*start=10') $true
Check 'Retry pass: recovers the missing rows'     (($msR | ForEach-Object ReqId | Sort-Object { [int]($_ -split '-')[1] }) -join ',') ((10..29 | ForEach-Object { "systems-$_" }) -join ',')
Check 'Retry pass: no row repeated'               (@($ms + $msR | ForEach-Object ReqId | Sort-Object -Unique).Count) 60
Check 'Retry pass: recovery logged as OK'         (@($script:testLog | Where-Object { $_.StartsWith('[OK]') -and $_ -like "*'systems' (Westmark) recovered on retry: 30 rows*" }).Count) 1
Check 'Retry pass: all recovered ends complete'   (@($script:testLog | Where-Object { $_.StartsWith('[OK]') -and $_ -like '*Microsoft complete: all 1 queued query recovered on retry*' }).Count) 1
Check 'Retry pass: cool-off from the profile'    (@($script:testLog | Where-Object { $_ -match "retrying 1 query that did not finish \(waiting [01] s first\)" }).Count) 1

# Still failing on the retry: named the way a lost query always was.
$script:testLog = @(); $script:MicrosoftRetry = @()
$script:msFailAt = @{ 'endpoint|0' = 10 }
$null = @(Get-MicrosoftJobs $msSrc)
$msR2 = @(Invoke-MicrosoftRetryPass $script:MicrosoftRetry)
Check 'Retry pass: nothing gained is no rows'     $msR2.Count 0
Check 'Retry pass: still lost is NOT COLLECTED'   (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like "*'endpoint' (Westmark) NOT COLLECTED this run after the retry*" }).Count) 1
Check 'Retry pass: empty queue does nothing'      @(Invoke-MicrosoftRetryPass @()).Count 0
# 1.8.3: one closing line says whether Microsoft ended complete.
Check 'Retry pass: lost query ends INCOMPLETE'    (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like '*Microsoft INCOMPLETE: 1 of 1 queued query still missing*' }).Count) 1
Check 'Get-MicrosoftJobs: RetryLater reset after' $script:RetryLater $false

# 1.8.3: a give-up that will be retried is a WARN; an ERROR only when nothing will.
Check 'give-up queued for retry is WARN'          (Get-GiveUpLevel -RetryLater $true) 'WARN'
Check 'give-up with no retry is ERROR'            (Get-GiveUpLevel -RetryLater $false) 'ERROR'
Check 'gap text: none read'                       (Get-MicrosoftGapText 0) 'NOT COLLECTED this run'
Check 'gap text: some read'                       (Get-MicrosoftGapText 40) 'only partly collected (40 rows)'
$t0 = [datetime]::new(2026, 11, 16, 13, 20, 43)
Check 'cool-off: full wait right after a failure' (Get-RetryCoolOffWait -CoolOffSec 120 -LastFailure $t0 -Now $t0) 120
Check 'cool-off: time already passed counts'      (Get-RetryCoolOffWait -CoolOffSec 120 -LastFailure $t0 -Now $t0.AddSeconds(100)) 20
Check 'cool-off: long past is no wait'            (Get-RetryCoolOffWait -CoolOffSec 120 -LastFailure $t0 -Now $t0.AddMinutes(10)) 0
Remove-Item Function:\Invoke-Json, Function:\Write-Log

Write-Host "`n-- WEB TIMEOUT: a stalled response body is bounded on PowerShell 7.4+ --"
$wt7 = Get-WebTimeoutParameter -HasOperationTimeout $true
$wt5 = Get-WebTimeoutParameter -HasOperationTimeout $false
Check 'timeout: 7.4+ bounds the body read'        $wt7['OperationTimeoutSeconds'] 45
Check 'timeout: 7.4+ keeps the connect limit'     $wt7['TimeoutSec'] 45
Check 'timeout: 5.1 has no operation timeout'     $wt5.ContainsKey('OperationTimeoutSeconds') $false
Check 'timeout: this host matches its cmdlet'     ((Get-Command Invoke-WebRequest).Parameters.ContainsKey('OperationTimeoutSeconds')) ($PSVersionTable.PSVersion -ge [version]'7.4')

# ---- SUMMARY BANNER (JobSweep.Summary.ps1), added 2026-11-13 ------------
Write-Host "`n-- SUMMARY BANNER: status from the counts --"
$sumPath = Join-Path (Split-Path -Parent $SweepScript) 'JobSweep.Summary.ps1'
Check 'summary helper ships beside the sweep' (Test-Path -LiteralPath $sumPath) $true
if (Test-Path -LiteralPath $sumPath) {
    . $sumPath
    Check 'status: all pass'        (Get-JobSweepStatus -Fail 0 -Skip 0) 'PASS'
    Check 'status: skips'           (Get-JobSweepStatus -Fail 0 -Skip 21) 'PASS WITH SKIPS'
    Check 'status: a fail wins'     (Get-JobSweepStatus -Fail 1 -Skip 21) 'FAIL'
    # 1.17.2: a blank line after the closing RESULT bar, so the prompt doesn't run into it.
    $sumLines = @(Write-JobSweepSummary -Script 'Example.ps1' -Pass 1 -Fail 0 -Skip 0 -PassThru 6>$null)
    Check 'summary ends with a blank line'      $sumLines[-1] ''
    Check 'summary bar comes before it'         ($sumLines[-2] -match '^#{60,}$') $true
    Check 'summary RESULT line before the bar'  $sumLines[-3] '##  RESULT: PASS  (Pass 1  Fail 0  Skip 0)'
    # A lint run after this one starts its first edition with no blank line,
    # so one blank line follows every RESULT bar.
    foreach ($n in 'Test-JobSweepFilters.ps1', 'Test-JobSweepLint.ps1') {
        $txt = [IO.File]::ReadAllText((Join-Path $PSScriptRoot $n))
        Check "$n first edition header has no leading blank" ($txt -match '"`n==== \$exe') $false
    }
}

Check 'Get-JsonValue: missing is null'   ($null -eq (Get-JsonValue ([pscustomobject]@{ a = 1 }) 'title')) $true
Check 'Get-JsonValue: null object'       ($null -eq (Get-JsonValue $null 'title')) $true
Check 'Get-JsonValue: present'           (Get-JsonValue ([pscustomobject]@{ title = 'x' }) 'title') 'x'

Write-Host "`n-- UNDER-COLLECTED: warn only when rows are really missing --"
Check 'gap equal to skipped is not missing' (Get-WorkdayShortfall -Claimed 1878 -Collected 1876 -Skipped 2) 0
Check 'gap beyond skipped is missing'       (Get-WorkdayShortfall -Claimed 601 -Collected 599 -Skipped 0) 2
Check 'no claimed total, no shortfall'      (Get-WorkdayShortfall -Claimed 0 -Collected 40 -Skipped 0) 0
Check 'over-collected is not negative'      (Get-WorkdayShortfall -Claimed 40 -Collected 45 -Skipped 0) 0

Write-Host "`n-- RETRY: 429 backs off longer, Retry-After is read in both forms --"
Check '429 waits 15 then 30, 60, 60'  ((1..4 | ForEach-Object { Get-RetryWait -Status 429 -RetryAfter 0 -Attempt $_ }) -join ',') '15,30,60,60'
Check '5xx keeps 2, 4, 8, 16'         ((1..4 | ForEach-Object { Get-RetryWait -Status 503 -RetryAfter 0 -Attempt $_ }) -join ',') '2,4,8,16'
Check 'Retry-After wins'              (Get-RetryWait -Status 429 -RetryAfter 45 -Attempt 1) 45
Check 'Retry-After capped at 300'     (Get-RetryWait -Status 429 -RetryAfter 3600 -Attempt 1) 300
Check 'Retry-After seconds'           (ConvertFrom-RetryAfter '120') 120
Check 'Retry-After HTTP-date'         (ConvertFrom-RetryAfter 'Mon, 09 Nov 2026 20:01:30 GMT' -Now ([datetime]::new(2026, 11, 9, 20, 0, 0, [DateTimeKind]::Utc))) 90
Check 'Retry-After past date is 0'    (ConvertFrom-RetryAfter 'Mon, 09 Nov 2026 19:00:00 GMT' -Now ([datetime]::new(2026, 11, 9, 20, 0, 0, [DateTimeKind]::Utc))) 0
Check 'Retry-After junk is 0'         (ConvertFrom-RetryAfter 'soon') 0

# A job system that is down (2.0.1). Every site used to be retried in full, so an
# outage at iCIMS held up a sweep of 19 employers for 13.5 minutes. The errors below
# are the ones 5.1 and 7 raise; nothing here uses the network.
Write-Host "`n-- RETRY: sites with no address --"
$nfWeb    = [System.Net.WebException]::new('The remote name could not be resolved', [System.Net.WebExceptionStatus]::NameResolutionFailure)
$nfSocket = { param([int]$Code) [Exception]::new('No such host is known.', [System.Net.Sockets.SocketException]::new($Code)) }
$nfRecord = { param($Exception) [System.Management.Automation.ErrorRecord]::new($Exception, 'x', 'NotSpecified', $null) }
Check 'no address: 5.1 error'              (Test-NameFailure (& $nfRecord $nfWeb)) $true
Check 'no address: 7 error, unknown host'  (Test-NameFailure (& $nfRecord (& $nfSocket 11001))) $true
Check 'no address: 7 error, name only'     (Test-NameFailure (& $nfRecord (& $nfSocket 11004))) $true
Check 'refused connection has an address'  (Test-NameFailure (& $nfRecord (& $nfSocket 10061))) $false
Check 'timeout has an address'             (Test-NameFailure (& $nfRecord ([System.Net.WebException]::new('timed out', [System.Net.WebExceptionStatus]::Timeout)))) $false
Check 'site domain'                        (Get-SiteDomain 'https://careers-example.icims.com/jobs/search?pr=1') 'icims.com'
Check 'site domain, two-part country end'  (Get-SiteDomain 'https://jobs.example.co.uk/') 'example.co.uk'
Check 'site domain, no address given'      (Get-SiteDomain '') ''

$script:nfLog = @(); $script:nfTries = 0; $script:nfUp = $false; $script:nfError = $nfWeb
$script:NameFailures = @{}; $script:MaxAttempts = 5; $script:RetryLater = $false
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '', Justification = 'Test stand-in for the collector''s own Write-Log; it records the lines.')]
    param([string]$Message, [string]$Level = 'INFO') $script:nfLog += "[$Level] $Message" }
function Start-Sleep {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '', Justification = 'Test stand-in, so the retries take no time.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test stand-in; changes nothing.')]
    param($Seconds, $Milliseconds) $null = $Seconds, $Milliseconds }
# How many times a site was tried.
$nfTry = { param([string]$Uri)
    $script:nfTries = 0
    try { $null = Invoke-WithRetry -Uri $Uri -Action { $script:nfTries++; if (-not $script:nfUp) { throw $script:nfError }; 'page' } }
    catch { Write-Verbose "expected: $($_.Exception.Message)" }
    return $script:nfTries }
Check 'outage: first site is retried in full'    (& $nfTry 'https://one.jobs.example/') 5
Check 'outage: same site again is tried once'    (& $nfTry 'https://one.jobs.example/page2') 1
Check 'outage: second site is retried in full'   (& $nfTry 'https://two.jobs.example/') 5
Check 'outage: third site is tried once'         (& $nfTry 'https://three.jobs.example/') 1
Check 'outage: said once in the log'             (@($script:nfLog -like '*Two jobs.example sites have no address*').Count) 1
Check 'outage: another domain keeps its retries' (& $nfTry 'https://one.other.example/') 5
$script:nfError = [System.Net.WebException]::new('timed out', [System.Net.WebExceptionStatus]::Timeout)
Check 'outage: no reply is tried once too'       (& $nfTry 'https://four.jobs.example/') 1
Check 'no outage: no reply keeps its retries'    (& $nfTry 'https://two.other.example/') 5
$script:nfError = [Exception]::new('server error') | Add-Member -NotePropertyName Response -NotePropertyValue ([pscustomobject]@{ StatusCode = 503; Headers = @() }) -PassThru
Check 'outage: a server error keeps its retries' (& $nfTry 'https://four.jobs.example/') 5
$script:nfUp = $true
Check 'outage over: the page comes back'         (Invoke-WithRetry -Uri 'https://five.jobs.example/' -Action { 'page' }) 'page'
$script:nfUp = $false; $script:nfError = $nfWeb
Check 'outage over: retries are back in full'    (& $nfTry 'https://six.jobs.example/') 5
Remove-Item Function:\Start-Sleep, Function:\Write-Log, Function:\Invoke-WithRetry
$script:NameFailures = @{}

# ---- APPLICANTPRO, added 2026-11-19 (1.9.0) -------------------------------
# Fictional pages in the shape <tenant>.applicantpro.com serves: the /jobs/ page
# holds no postings, only the board's domain id (after rootDomainId, which must
# not be taken for it); /core/jobs/<domainId>?getParams={} answers the list as
# JSON; each posting's page carries a schema.org JobPosting block; the sitemap
# names every open posting and is the failover.
Write-Host "`n-- APPLICANTPRO: domain id, JSON list, JobPosting detail, sitemap failover --"
$apPage = @'
<script>window.courierCurrentRouteData = {"domain_id":"9001","career_site_name":"Example CU","root_domain_title":"Example","root_domain_id":"4"};</script>
<job-listings v-bind="componentData"></job-listings>
<script>var componentData = { organizationId : 7001, rootDomainId : 4, domainId : 9001, domainName : "applicantpro.com", domainTitle : "Example Credit Union" };</script>
'@
Check 'ApplicantPro domain id, not the root one' (Get-ApplicantProDomainId $apPage) '9001'
Check 'ApplicantPro domain id from route data'   (Get-ApplicantProDomainId '<script>x = {"domain_id":"9002","root_domain_id":"4"};</script>') '9002'
Check 'ApplicantPro root id alone is no id'      (Get-ApplicantProDomainId '<script>a = { rootDomainId : 4 }; b = {"root_domain_id":"4"}</script>') ''
Check 'ApplicantPro no page, no id'              (Get-ApplicantProDomainId '') ''

Check 'ApplicantPro pay per hour'   (ConvertTo-ApplicantProPay '27.50' '33.25' 'per hour') '$27.50 - $33.25 per hour'
Check 'ApplicantPro pay per year'   (ConvertTo-ApplicantProPay '88000' '104000' 'per year') '$88,000 - $104,000'
Check 'ApplicantPro pay YEAR unit'  (ConvertTo-ApplicantProPay '76000' '91000' 'YEAR') '$76,000 - $91,000'
Check 'ApplicantPro pay other unit' (ConvertTo-ApplicantProPay '1' '250000' 'other') ''
Check 'ApplicantPro pay no figures' (ConvertTo-ApplicantProPay $null $null 'per hour') ''

$apList = @'
{"success":true,"message":"list","data":{"jobCount":4,"jobs":[
 {"id":9100001,"title":"Service Desk Technician","city":"Harborview","abbreviation":"WM","stateName":"Westmark","workplaceType":"Work from home flexibility","payType":"Hourly","payTypeFrame":"per hour","minSalary":"27.50","maxSalary":"33.25","startDateRef":"Oct 30, 2026","jobUrl":"https://examplecu.applicantpro.com/jobs/9100001"},
 {"id":9100002,"title":"IT Infrastructure Support Engineer ","city":"Harborview","abbreviation":"WM","workplaceType":"Fully remote","payTypeFrame":"per year","minSalary":"88000","maxSalary":"104000","startDateRef":"Jul 3, 2026","jobUrl":"https://examplecu.applicantpro.com/jobs/9100002"},
 {"id":9100003,"title":"","city":"Harborview","abbreviation":"WM"},
 {"id":9100004,"title":"Join Our Talent Network","city":null,"abbreviation":null,"stateName":"Westmark","workplaceType":null,"payType":"Other","payTypeFrame":"other","minSalary":"1","maxSalary":"250000","startDateRef":"Mar 15, 2025"}
]}}
'@ | ConvertFrom-Json
$aj = @(@($apList.data.jobs) | ForEach-Object { ConvertFrom-ApplicantProJob $_ })
Check 'ApplicantPro hybrid stays a place'   $aj[0].Location 'Harborview, WM'
Check 'ApplicantPro fully remote'           $aj[1].Location 'Remote | Harborview, WM'
Check 'ApplicantPro start date as ISO'      $aj[0].Posted '2026-10-30'
Check 'ApplicantPro one-digit day'          $aj[1].Posted '2026-07-03'
Check 'ApplicantPro title trimmed'          $aj[1].Title 'IT Infrastructure Support Engineer'
Check 'ApplicantPro pay from the list'      $aj[0].Pay '$27.50 - $33.25 per hour'
Check 'ApplicantPro no title is null'       ($null -eq $aj[2]) $true
Check 'ApplicantPro state name fallback'    $aj[3].Location 'Westmark'
Check 'ApplicantPro placeholder has no pay' $aj[3].Pay ''
Check 'ApplicantPro id is text'             $aj[0].Id '9100001'

$apDetail = @'
<html><head><script type="application/ld+json">{"@context":"https://schema.org","@type":"Organization","name":"Example"}</script>
<script type="application/ld+json">{"@context":"http://schema.org/","@type":"JobPosting","title":"IT Infrastructure Support Engineer",
"description":"<p>Run <strong>Intune</strong> and Entra ID for 40 branches.</p><ul><li>3+ years of endpoint support</li></ul>",
"datePosted":"2026-07-03 00:00:00","validThrough":"2031-07-03 00:00:00T23:59","employmentType":"FULL_TIME",
"baseSalary":{"@type":"MonetaryAmount","currency":"USD","value":{"@type":"QuantitativeValue","unitText":"YEAR","minValue":"88000","maxValue":"104000"}},
"jobLocation":{"@type":"Place","address":{"@type":"PostalAddress","streetAddress":"1 Dock St","addressLocality":"Harborview","addressRegion":"WM","addressCountry":"US"}}}</script>
</head><body>...</body></html>
'@
$ad = ConvertFrom-ApplicantProDetail $apDetail
Check 'ApplicantPro detail: JobPosting found past other blocks' $ad.Title 'IT Infrastructure Support Engineer'
Check 'ApplicantPro detail: description as text' ($ad.Content -like 'Run Intune and Entra ID for 40 branches.*3+ years of endpoint support*') $true
Check 'ApplicantPro detail: place'               $ad.Location 'Harborview, WM'
Check 'ApplicantPro detail: posted date only'    $ad.Posted '2026-07-03'
Check 'ApplicantPro detail: pay from baseSalary' $ad.Pay '$88,000 - $104,000'
Check 'ApplicantPro detail: telecommute is Remote' (ConvertFrom-ApplicantProDetail '<script type="application/ld+json">{"@type":"JobPosting","title":"A","jobLocationType":"TELECOMMUTE","jobLocation":{"address":{"addressRegion":"WM"}}}</script>').Location 'Remote | WM'
Check 'ApplicantPro detail: no block is null'    ($null -eq (ConvertFrom-ApplicantProDetail '<html>none</html>')) $true
Check 'ApplicantPro detail: bad JSON is skipped' ($null -eq (ConvertFrom-ApplicantProDetail '<script type="application/ld+json">{ not json</script>')) $true

$apMap = @'
<?xml version='1.0' encoding='UTF-8'?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
  <url><loc>https://www.applicantpro.com/openings/examplecu/jobs/9100002</loc><lastmod>2026-07-03</lastmod></url>
  <url><loc>https://www.applicantpro.com/openings/examplecu/jobs/9100005</loc><lastmod>2026-11-02</lastmod></url>
  <url><loc>https://www.applicantpro.com/openings/examplecu/jobs/9100002</loc><lastmod>2026-07-03</lastmod></url>
  <url><loc>https://www.applicantpro.com/openings/examplecu/jobs/</loc><lastmod>2026-11-19</lastmod></url>
</urlset>
'@
Check 'ApplicantPro sitemap ids, once each, no list page' ((Get-ApplicantProSitemapId $apMap) -join ',') '9100002,9100005'
Check 'ApplicantPro empty sitemap'                        (@(Get-ApplicantProSitemapId '<urlset></urlset>').Count) 0

$script:testLog = @()
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the collector''s own Write-Log; records lines instead of printing them.')]
    param([string]$Message, [string]$Level = 'INFO')
    $script:testLog += "[$Level] $Message"
}
$script:apCalls = @(); $script:apListFails = $false
function Invoke-Html { param([string]$Uri)
    $script:apCalls += $Uri
    if ($Uri -like '*/jobs/') { return $apPage }
    if ($Uri -like '*/job_site_map.xml') { return $apMap }
    if ($Uri -like '*/jobs/9100002.html') { return $apDetail }
    if ($Uri -like '*/jobs/9100001.html') { return '<script type="application/ld+json">{"@type":"JobPosting","title":"Service Desk Technician","description":"<p>Desk support for branches.</p>"}</script>' }
    throw "HTTP 404 from the fake page $Uri"
}
function Invoke-Json { param([string]$Uri)
    $script:apCalls += $Uri
    if ($Uri -like '*/core/jobs/9001?getParams=%7B%7D') { if ($script:apListFails) { throw 'HTTP 500 from the fake list' } else { return $apList } }
    throw "unexpected URI $Uri"
}
$apSrc = @{ Company = 'Example Credit Union'; Tenant = 'ExampleCU' }
$ap = @(Get-ApplicantProJobs $apSrc)
Check 'ApplicantPro: titleless left out'        (($ap | ForEach-Object Title) -join ', ') 'Service Desk Technician, IT Infrastructure Support Engineer, Join Our Talent Network'
Check 'ApplicantPro: titleless row counted'     (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like '*ApplicantPro Example Credit Union: skipped 1 row*' }).Count) 1
Check 'ApplicantPro: tenant lower-cased'        $script:apCalls[0] 'https://examplecu.applicantpro.com/jobs/'
Check 'ApplicantPro: list from the domain id'   $script:apCalls[1] 'https://examplecu.applicantpro.com/core/jobs/9001?getParams=%7B%7D'
Check 'ApplicantPro: key by job id'             $ap[0].Key 'ApplicantPro|9100001'
Check 'ApplicantPro: url is the posting page'   $ap[0].Url 'https://examplecu.applicantpro.com/jobs/9100001'
Check 'ApplicantPro: detail is the .html page'  $ap[0].DetailPath 'https://examplecu.applicantpro.com/jobs/9100001.html'
Check 'ApplicantPro: list pay on the posting'   $ap[0].Pay '$27.50 - $33.25 per hour'
Check 'ApplicantPro: no text before detail'     $ap[0].Content ''
Check 'ApplicantPro: count matches, no warning' (@($script:testLog | Where-Object { $_ -like '*the board says*' }).Count) 0
Check 'ApplicantPro: log names the list'        (@($script:testLog | Where-Object { $_ -like '*ApplicantPro Example Credit Union: 3 postings -- JSON list, domain 9001*' }).Count) 1

$script:apCalls = @()
$apPin = @(Get-ApplicantProJobs @{ Company = 'Example Credit Union'; Tenant = 'examplecu'; DomainId = '9001' })
Check 'ApplicantPro: DomainId skips the page'   (@($script:apCalls | Where-Object { $_ -like '*/jobs/' }).Count) 0
Check 'ApplicantPro: DomainId still lists'      $apPin.Count 3

$apList.data.jobCount = 9
$script:testLog = @()
$null = @(Get-ApplicantProJobs $apSrc)
Check 'ApplicantPro: short list is a warning'   (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like '*the board says 9 postings but the list gave 4*' }).Count) 1
$apList.data.jobCount = 4

Add-ApplicantProDetail $ap[1]
Check 'ApplicantPro detail: content filled'     ($ap[1].Content -like 'Run Intune*') $true
Check 'ApplicantPro detail: list pay kept'      $ap[1].Pay '$88,000 - $104,000'
$ap[0].ListPay = ''
Add-ApplicantProDetail $ap[0]
Check 'ApplicantPro detail: no pay anywhere'    $ap[0].Pay ''
Check 'ApplicantPro detail: page text read'     $ap[0].Content 'Desk support for branches.'
$script:testLog = @()
Add-ApplicantProDetail $ap[2]
Check 'ApplicantPro detail: failure is a warning' (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like '*detail fetch failed for Example Credit Union / Join Our Talent Network*' }).Count) 1
Check 'ApplicantPro detail: failure keeps row'  $ap[2].Title 'Join Our Talent Network'

# Failover: the list fails, so the sitemap and each posting's page stand in.
$script:apListFails = $true
$script:testLog = @()
$apF = @(Get-ApplicantProJobs $apSrc)
Check 'ApplicantPro failover: list failure warned'   (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like '*list failed (HTTP 500 from the fake list)*' }).Count) 1
Check 'ApplicantPro failover: postings from pages'   (($apF | ForEach-Object Title) -join ', ') 'IT Infrastructure Support Engineer'
Check 'ApplicantPro failover: unloadable page warned' (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like '*posting 9100005 did not load*' }).Count) 1
Check 'ApplicantPro failover: text already in'      ($apF[0].Content -like 'Run Intune*') $true
Check 'ApplicantPro failover: pay from the page'    $apF[0].Pay '$88,000 - $104,000'
Check 'ApplicantPro failover: place from the page'  $apF[0].Location 'Harborview, WM'
Check 'ApplicantPro failover: log says how'         (@($script:testLog | Where-Object { $_ -like '*1 postings -- sitemap and posting pages (failover), 2 listed, 1 did not load*' }).Count) 1
$script:apListFails = $false
Remove-Item Function:\Invoke-Html, Function:\Invoke-Json, Function:\Write-Log

# ---- SMARTRECRUITERS, added 1.14.0 ---------------------------------------
# The Posting API is closed to crawlers, so the board is read from its public
# career-site page: postings grouped by department, more groups behind
# <data-more>?page=N, and more postings in a group behind the group's own
# data-more with type, value and page. Fixtures are trimmed copies of that
# markup with invented postings.
Write-Host "`n-- SmartRecruiters: board page, its paging, posting microdata --"
$srLi = { param($id, $title) "<li class=""opening-job job""><a href=""https://jobs.smartrecruiters.com/ExampleOutfitters1/$id-$($title.ToLower() -replace '[^a-z]+','-')"" class=""link--block details js-job-ad-link""><h4 class=""details-title job-title"">$title</h4><p class=""details-desc job-desc""><span>Full-time</span></p></a></li>" }
$srBoard = '<div class="openings-body js-openings"><div data-groups-pages="2" data-page="0" data-more="/ExampleOutfitters1/api/groups" class="js-openings-load">' +
    '<section data-qty="2" class="openings-section opening opening--grouped js-group"><header><h3 class="opening-title title">Retail</h3></header><ul class="opening-jobs js-group-list">' +
    (& $srLi '744000000000101' 'Store Associate') + (& $srLi '744000000000102' 'Store Lead') + '</ul></section>' +
    '<section data-qty="3" class="openings-section opening opening--grouped js-group"><header><h3 class="opening-title title">Information Technology</h3></header><ul class="opening-jobs js-group-list">' +
    (& $srLi '744000000000201' 'Systems Administrator') + (& $srLi '744000000000202' 'IT Support Specialist &amp; Trainer') +
    '<li class="js-more-container"><a href="#" class="js-more" data-page="0" data-value="5100001" data-type="department" data-more="/ExampleOutfitters1/api/more">Show more</a></li></ul></section>' +
    '</div></div>'
$srGroups1 = '<section data-qty="1" class="openings-section opening opening--grouped js-group"><header><h3 class="opening-title title">Finance</h3></header><ul class="opening-jobs js-group-list">' +
    (& $srLi '744000000000301' 'Payroll Analyst') + '</ul></section>'
$srMore1 = (& $srLi '744000000000203' 'Network Engineer') + (& $srLi '744000000000201' 'Systems Administrator')
$srJob = '<main><h1 class="job-title spl-text-h3" itemprop="title">Systems Administrator</h1><ul class="job-details">' +
    '<li itemprop="jobLocation"><span itemprop="address"><spl-job-location formattedAddress="Harborview, WM, United States" workplaceType="hybrid"></spl-job-location>' +
    '<meta itemprop="addressCountry" content="United States"><meta itemprop="addressLocality" content="Harborview"><meta itemprop="addressRegion" content="WM"></span></li></ul>' +
    '<meta itemprop="datePosted" content="2026-11-02T18:58:55.543Z"><div class="job-sections"><div itemprop="description">' +
    '<section class="job-section" id="st-companyDescription"><h2 class="title">Company Description</h2><div class="wysiwyg"><p>Example Outfitters sells gear.</p></div></section>' +
    '<section class="job-section" id="st-jobDescription"><h2 class="title">Job Description</h2><div class="wysiwyg"><p>Run Intune &amp; Entra ID.</p><p>Pay: $70,000 - $80,000 per year.</p></div></section>' +
    '</div></div></main>'

Check 'SR board name kept as given'   (Get-SmartRecruitersBoard @{ Board = ' ExampleOutfitters1 ' }) 'ExampleOutfitters1'
$srBad = try { Get-SmartRecruitersBoard @{ Board = 'Example/../x' }; 'accepted' } catch { 'refused' }
Check 'SR board name with a slash refused' $srBad 'refused'
$srNone = try { Get-SmartRecruitersBoard @{ Company = 'x' }; 'accepted' } catch { 'refused' }
Check 'SR missing board refused'      $srNone 'refused'

$sb = ConvertFrom-SmartRecruitersBoard $srBoard 'ExampleOutfitters1'
Check 'SR board: postings read'       (($sb.Jobs | ForEach-Object Title) -join ', ') 'Store Associate, Store Lead, Systems Administrator, IT Support Specialist & Trainer'
Check 'SR board: id from the link'    $sb.Jobs[2].Id '744000000000201'
Check 'SR board: link kept'           $sb.Jobs[2].Url 'https://jobs.smartrecruiters.com/ExampleOutfitters1/744000000000201-systems-administrator'
Check 'SR board: groups and counts'   (($sb.Groups | ForEach-Object { '{0}={1}/{2}' -f $_.Name, @($_.Ids).Count, $_.Qty }) -join ', ') 'Retail=2/2, Information Technology=2/3'
Check 'SR board: group more link'     ('{0}|{1}|{2}' -f $sb.Groups[1].More, $sb.Groups[1].Type, $sb.Groups[1].Value) '/ExampleOutfitters1/api/more|department|5100001'
Check 'SR board: groups paging'       ('{0}|{1}|{2}' -f $sb.More, $sb.Pages, $sb.Page) '/ExampleOutfitters1/api/groups|2|0'
Check 'SR board: other board ignored' (ConvertFrom-SmartRecruitersBoard (& $srLi '744000000000999' 'Elsewhere') 'OtherBoard').Jobs.Count 0
Check 'SR board: fragment of li only' ((ConvertFrom-SmartRecruitersBoard $srMore1 'ExampleOutfitters1').Jobs.Count) 2
Check 'SR board: empty page'          ((ConvertFrom-SmartRecruitersBoard '' 'ExampleOutfitters1').Jobs.Count) 0
Check 'SR url: board path'            (Get-SmartRecruitersUrl '/ExampleOutfitters1/api/groups' 'page=1') 'https://careers.smartrecruiters.com/ExampleOutfitters1/api/groups?page=1'
$srOff = try { Get-SmartRecruitersUrl 'https://api.smartrecruiters.com/v1/companies/x/postings' 'page=1'; 'followed' } catch { 'refused' }
Check 'SR url: API host never followed' $srOff 'refused'

$sj = ConvertFrom-SmartRecruitersJobPage $srJob
Check 'SR page: title'                $sj.Title 'Systems Administrator'
Check 'SR page: US place is city, region' $sj.Location 'Harborview, WM'
Check 'SR page: hybrid stays a place' ($sj.Location -notlike 'Remote*') $true
Check 'SR page: date only'            $sj.Posted '2026-11-02'
Check 'SR page: sections as text'     ($sj.Content -like 'Company Description*Example Outfitters sells gear.*Run Intune & Entra ID.*') $true
Check 'SR page: abroad is city, country' (ConvertFrom-SmartRecruitersJobPage ($srJob -replace 'content="United States"', 'content="Eastland"' -replace 'content="Harborview"', 'content="Northport"')).Location 'Northport, Eastland'
Check 'SR page: remote in front'      (ConvertFrom-SmartRecruitersJobPage ($srJob -replace 'workplaceType="hybrid"', 'workplaceType="remote"')).Location 'Remote | Harborview, WM'
Check 'SR page: no title is null'     ($null -eq (ConvertFrom-SmartRecruitersJobPage '<main>nothing</main>')) $true

$script:testLog = @()
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the collector''s own Write-Log; records lines instead of printing them.')]
    param([string]$Message, [string]$Level = 'INFO')
    $script:testLog += "[$Level] $Message"
}
$script:srCalls = @(); $script:srShort = $false
function Invoke-Html { param([string]$Uri)
    $script:srCalls += $Uri
    switch -Wildcard ($Uri) {
        'https://careers.smartrecruiters.com/ExampleOutfitters1' { return $srBoard }
        '*/api/groups?page=1' { return $srGroups1 }
        '*/api/more?type=department&value=5100001&page=1' { if ($script:srShort) { return '' } else { return $srMore1 } }
        '*/744000000000201' { return $srJob }
    }
    throw "HTTP 404 from the fake page $Uri"
}
$script:Throttle = 0
$srSrc = @{ Company = 'Example Outfitters'; Board = 'ExampleOutfitters1' }
$sr = @(Get-SmartRecruitersJobs $srSrc)
Check 'SR: every group read'          $sr.Count 6
Check 'SR: board, groups page, group more' ($script:srCalls -join ' ') 'https://careers.smartrecruiters.com/ExampleOutfitters1 https://careers.smartrecruiters.com/ExampleOutfitters1/api/groups?page=1 https://careers.smartrecruiters.com/ExampleOutfitters1/api/more?type=department&value=5100001&page=1'
Check 'SR: no page past data-groups-pages' (@($script:srCalls | Where-Object { $_ -like '*groups?page=2' }).Count) 0
Check 'SR: never the Posting API'     (@($script:srCalls | Where-Object { $_ -like '*api.smartrecruiters.com*' }).Count) 0
Check 'SR: key by posting id'         $sr[2].Key 'SmartRecruiters|744000000000201'
Check 'SR: url is the posting link'   $sr[2].Url 'https://jobs.smartrecruiters.com/ExampleOutfitters1/744000000000201-systems-administrator'
Check 'SR: detail is the posting page' $sr[2].DetailPath 'https://jobs.smartrecruiters.com/ExampleOutfitters1/744000000000201'
Check 'SR: no place before detail'    $sr[2].Location ''
Check 'SR: unknown place passes screen' (Test-LocationMatch $sr[2].Location).Ok $true
Check 'SR: counts match, no warning'  (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') }).Count) 0
Check 'SR: log names groups and board' (@($script:testLog | Where-Object { $_ -like '*SmartRecruiters Example Outfitters: 6 postings in 3 groups (board ExampleOutfitters1)*' }).Count) 1

$script:srShort = $true; $script:testLog = @(); $script:srCalls = @()
$srS = @(Get-SmartRecruitersJobs $srSrc)
Check 'SR: short read still returns'  $srS.Count 5
Check 'SR: short read is a warning'   (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like "*the board's groups say 6 postings but 5 were read*" }).Count) 1
$script:srShort = $false

# 1.23.2: a board with no groups is one flat list whose "load more" block is the
# ul itself, with no page count. It used to stop at the first page in silence.
$srFlat = '<section class="openings-section opening opening--columned"><ul data-page="0" data-more="/ExampleFlat/api/more" class="opening-jobs js-openings-load">' +
    ((& $srLi '744000000000401' 'Store Associate') + (& $srLi '744000000000402' 'Store Lead') -replace 'ExampleOutfitters1', 'ExampleFlat') + '</ul></section>'
$sf = ConvertFrom-SmartRecruitersBoard $srFlat 'ExampleFlat'
Check 'SR flat board: more link read' ('{0}|{1}|{2}|{3}' -f $sf.More, $sf.Pages, $sf.Page, $sf.Groups.Count) '/ExampleFlat/api/more|0|0|0'
$script:srFlatFail = $false
function Invoke-Html { param([string]$Uri)
    $script:srCalls += $Uri
    $more = @{ '1' = '744000000000403', 'Systems Administrator'; '2' = '744000000000404', 'Network Engineer' }
    if ($Uri -eq 'https://careers.smartrecruiters.com/ExampleFlat') { return $srFlat }
    if ($Uri -match '/ExampleFlat/api/more\?page=(\d+)$') {
        $n = $Matches[1]
        if ($script:srFlatFail -and $n -eq '2') { throw 'HTTP 503 from the fake page' }
        if ($more.ContainsKey($n)) { return ((& $srLi $more[$n][0] $more[$n][1]) -replace 'ExampleOutfitters1', 'ExampleFlat') }
        return ''
    }
    throw "HTTP 404 from the fake page $Uri"
}
$srFlatSrc = @{ Company = 'Example Flat'; Board = 'ExampleFlat' }
$script:srCalls = @(); $script:testLog = @()
$srF = @(Get-SmartRecruitersJobs $srFlatSrc)
Check 'SR flat board: every page read' (($srF | ForEach-Object Title) -join ', ') 'Store Associate, Store Lead, Systems Administrator, Network Engineer'
Check 'SR flat board: stops at the empty page' (($script:srCalls | ForEach-Object { ($_ -split '/')[-1] }) -join ' ') 'ExampleFlat more?page=1 more?page=2 more?page=3'
Check 'SR flat board: full read, no warning' (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') }).Count) 0
$script:srFlatFail = $true; $script:testLog = @()
Check 'SR flat board: failed page keeps the rest' @(Get-SmartRecruitersJobs $srFlatSrc).Count 3
Check 'SR flat board: failed page is a warning' (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like '*Example Flat: page 2 failed*keeping the 3 postings*' }).Count) 1

# 1.23.2: a group by place has an encoded value, and encoding it twice got no postings.
$srPlace = '<div data-groups-pages="1" data-page="0" data-more="/ExamplePlaces/api/groups" class="js-openings-load"><section data-qty="2" class="openings-section"><h3 class="opening-title title">Harborview, WM</h3><ul>' +
    ((& $srLi '744000000000501' 'Store Lead') -replace 'ExampleOutfitters1', 'ExamplePlaces') +
    '</ul><a data-page="0" data-value="Harborview%2C%20WM%2C%20US" data-type="location" data-more="/ExamplePlaces/api/more" class="js-more">Show more</a></section></div>'
Check 'SR place group: value in plain text' (ConvertFrom-SmartRecruitersBoard $srPlace 'ExamplePlaces').Groups[0].Value 'Harborview, WM, US'
function Invoke-Html { param([string]$Uri)
    if ($Uri -eq 'https://careers.smartrecruiters.com/ExamplePlaces') { return $srPlace }
    if ($Uri -ceq 'https://careers.smartrecruiters.com/ExamplePlaces/api/more?type=location&value=Harborview%2C%20WM%2C%20US&page=1') { return ((& $srLi '744000000000502' 'IT Technician') -replace 'ExampleOutfitters1', 'ExamplePlaces') }
    return ''
}
$script:testLog = @()
Check 'SR place group: the rest is read' ((@(Get-SmartRecruitersJobs @{ Company = 'Example Places'; Board = 'ExamplePlaces' }) | ForEach-Object Title) -join ', ') 'Store Lead, IT Technician'
Check 'SR place group: counts match, no warning' (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') }).Count) 0
function Invoke-Html { param([string]$Uri) if ($Uri -like '*/744000000000201') { return $srJob }; throw "HTTP 404 from the fake page $Uri" }

Add-SmartRecruitersDetail $sr[2]
Check 'SR detail: place filled'       $sr[2].Location 'Harborview, WM'
Check 'SR detail: date filled'        $sr[2].Posted '2026-11-02'
Check 'SR detail: pay from the text'  $sr[2].Pay '$70,000 - $80,000 per year'
Check 'SR detail: text filled'        ($sr[2].Content -like '*Run Intune & Entra ID.*') $true
$script:testLog = @()
Add-SmartRecruitersDetail $sr[0]
Check 'SR detail: failure is a warning' (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like '*detail fetch failed for Example Outfitters / Store Associate*' }).Count) 1
Check 'SR detail: failure keeps row'  $sr[0].Title 'Store Associate'
Remove-Item Function:\Invoke-Html, Function:\Write-Log

# ---- ASHBY, added 1.17.0 -----------------------------------------------------
# One call to the public job-board API returns every listed posting with its
# text and, with includeCompensation, its pay band. The fixture follows the
# API's shape; publishedAt arrives as a DateTime on PowerShell 7 and as text on 5.1.
Write-Host "`n-- Ashby: job-board API rows, pay band, board name --"
$abJson = @'
{ "apiVersion": "1", "jobs": [
  { "id": "00000000-0000-4000-8000-000000000001", "title": "Systems Administrator", "location": "US - Westmark",
    "secondaryLocations": [ { "location": "US - Westmark" }, { "location": "US - Eastland" } ],
    "workplaceType": "Hybrid", "isRemote": true, "isListed": true, "publishedAt": "2026-11-02T18:58:55.543+00:00",
    "jobUrl": "https://jobs.ashbyhq.com/exampleoutfitters/00000000-0000-4000-8000-000000000001",
    "descriptionPlain": "Run Intune and Entra ID for Example Outfitters.", "descriptionHtml": "<p>ignored</p>",
    "compensation": { "summaryComponents": [
      { "compensationType": "Salary", "interval": "1 YEAR", "currencyCode": "EUR", "minValue": 60000, "maxValue": 70000 },
      { "compensationType": "Salary", "interval": "1 YEAR", "currencyCode": "USD", "minValue": 120000, "maxValue": 150000 } ] } },
  { "id": "00000000-0000-4000-8000-000000000002", "title": "IT Support Specialist", "location": "US - Westmark",
    "secondaryLocations": [], "workplaceType": "Remote", "isRemote": true, "isListed": true, "publishedAt": "2026-11-20T01:00:00.000+00:00",
    "jobUrl": "https://jobs.ashbyhq.com/exampleoutfitters/00000000-0000-4000-8000-000000000002",
    "descriptionPlain": "", "descriptionHtml": "<p>Support &amp; train staff.</p>",
    "compensation": { "summaryComponents": [
      { "compensationType": "Salary", "interval": "1 HOUR", "currencyCode": "USD", "minValue": 32.5, "maxValue": 41 } ] } },
  { "id": "00000000-0000-4000-8000-000000000003", "title": "Store Associate", "location": "Remote - United States",
    "secondaryLocations": [], "workplaceType": null, "isRemote": true, "isListed": true, "publishedAt": "2026-10-01T00:00:00.000+00:00",
    "jobUrl": "https://jobs.ashbyhq.com/exampleoutfitters/00000000-0000-4000-8000-000000000003",
    "descriptionPlain": "Help customers.", "compensation": { "summaryComponents": [] } },
  { "id": "00000000-0000-4000-8000-000000000004", "title": "Hidden Role", "location": "US - Westmark",
    "isListed": false, "publishedAt": "2026-10-01T00:00:00.000+00:00", "descriptionPlain": "x" },
  { "id": "00000000-0000-4000-8000-000000000005", "title": " ", "location": "US - Westmark", "isListed": true, "descriptionPlain": "x" }
] }
'@
$abRows = @(($abJson | ConvertFrom-Json).jobs)

Check 'Ashby board name trimmed'      (Get-AshbyBoard @{ Board = ' exampleoutfitters ' }) 'exampleoutfitters'
$abBad = try { Get-AshbyBoard @{ Board = 'example/../x' }; 'accepted' } catch { 'refused' }
Check 'Ashby board name with a slash refused' $abBad 'refused'
$abNone = try { Get-AshbyBoard @{ Company = 'x' }; 'accepted' } catch { 'refused' }
Check 'Ashby missing board refused'   $abNone 'refused'

$a1 = ConvertFrom-AshbyJob $abRows[0]
Check 'Ashby row: title, id and link' ('{0}|{1}|{2}' -f $a1.Title, $a1.Id, $a1.Url) 'Systems Administrator|00000000-0000-4000-8000-000000000001|https://jobs.ashbyhq.com/exampleoutfitters/00000000-0000-4000-8000-000000000001'
Check 'Ashby row: date only, either edition' $a1.Posted '2026-11-02'
Check 'Ashby row: other places, no repeat' $a1.Location 'US - Westmark | US - Eastland'
Check 'Ashby row: hybrid is not remote' ($a1.Location -notlike 'Remote*') $true
Check 'Ashby row: plain text used'    ($a1.Content -like '*Run Intune and Entra ID*' -and $a1.Content -notlike '*ignored*') $true
Check 'Ashby row: USD band, EUR skipped' ($a1.Content -like 'Pay range: $120,000 - $150,000 per year*') $true
Check 'Ashby row: pay reader finds it' (Get-PayRange $a1.Content) '$120,000 - $150,000 per year'
$a2 = ConvertFrom-AshbyJob $abRows[1]
Check 'Ashby row: remote in front'    $a2.Location 'Remote | US - Westmark'
Check 'Ashby row: html when no plain text' ($a2.Content -like '*Support & train staff.*') $true
Check 'Ashby row: hourly band'        (Get-PayRange $a2.Content) '$32.50 - $41 per hour'
$a3 = ConvertFrom-AshbyJob $abRows[2]
Check 'Ashby row: isRemote when no workplace type, no double Remote' $a3.Location 'Remote - United States'
Check 'Ashby row: no band, no pay'    (Get-PayRange $a3.Content) ''
Check 'Ashby row: unlisted is null'   ($null -eq (ConvertFrom-AshbyJob $abRows[3])) $true
Check 'Ashby row: blank title is null' ($null -eq (ConvertFrom-AshbyJob $abRows[4])) $true

$script:testLog = @()
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the collector''s own Write-Log; records lines instead of printing them.')]
    param([string]$Message, [string]$Level = 'INFO')
    $script:testLog += "[$Level] $Message"
}
$script:abCalls = @(); $script:abBody = $abJson
function Invoke-Json { param([string]$Uri)
    $script:abCalls += $Uri
    if ($Uri -like 'https://api.ashbyhq.com/posting-api/job-board/exampleoutfitters*') { return ($script:abBody | ConvertFrom-Json) }
    throw "HTTP 404 from the fake API $Uri"
}
$ab = @(Get-AshbyJobs @{ Company = 'Example Outfitters'; Board = 'exampleoutfitters' })
Check 'Ashby: listed rows only'       $ab.Count 3
Check 'Ashby: one call, with pay'     ($script:abCalls -join ' ') 'https://api.ashbyhq.com/posting-api/job-board/exampleoutfitters?includeCompensation=true'
Check 'Ashby: key by posting id'      $ab[0].Key 'Ashby|00000000-0000-4000-8000-000000000001'
Check 'Ashby: pay on the posting'     $ab[0].Pay '$120,000 - $150,000 per year'
Check 'Ashby: skipped rows are a warning' (@($script:testLog | Where-Object { $_ -like '[[]WARN] *Ashby Example Outfitters: skipped 2 row(s)*' }).Count) 1
$script:abBody = '{ "apiVersion": "1" }'
function Invoke-WebRequest {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in, so that no test reaches a real site.')]
    param()
    throw 'HTTP 404 from the fake board page'
}
$abNo = try { $null = Get-AshbyJobs @{ Company = 'Example Outfitters'; Board = 'exampleoutfitters' }; 'returned' } catch { 'threw' }
Check 'Ashby: no jobs list fails loudly' $abNo 'threw'
Remove-Item Function:\Invoke-Json, Function:\Write-Log, Function:\Invoke-WebRequest

# ---- LEVER IN FULL, added 1.23.7 ----------------------------------------------
# The field names are the postings API's own; the employer and the postings are invented.
Write-Host "`n-- Lever: every place, the remote setting, pay fields, closing text --"
$lvJson = @'
[
 { "id": "00000000-0000-4000-8000-000000000011", "text": "Systems Administrator", "workplaceType": "onsite", "createdAt": 1765000000000,
   "hostedUrl": "https://jobs.lever.co/examplefintech/00000000-0000-4000-8000-000000000011",
   "categories": { "location": "Brookfield, WM", "allLocations": [ "Brookfield, WM", "Harborview, WM" ] },
   "descriptionPlain": "Keep the servers running.", "lists": [ { "text": "You bring", "content": "<li>Patience</li>" } ],
   "additionalPlain": "A valid driver's license is required.",
   "salaryRange": { "min": 71500, "max": 93500, "currency": "USD", "interval": "per-year-salary" } },
 { "id": "00000000-0000-4000-8000-000000000012", "text": "Help Desk Lead", "workplaceType": "remote",
   "categories": { "location": "Brookfield, WM" }, "description": "<p>Lead the desk.</p>", "additional": "<p>Paid at $31.25 to $42.75 per hour.</p>" },
 { "id": "00000000-0000-4000-8000-000000000013", "text": "Endpoint Engineer", "workplaceType": "remote",
   "categories": { "location": "United States (Remote)", "allLocations": [ "United States (Remote)" ] },
   "salaryRange": { "min": 27.5, "max": 38.5, "currency": "USD", "interval": "per-hour-wage" } },
 { "id": "00000000-0000-4000-8000-000000000014", "text": "IT Analyst", "workplaceType": "unspecified" }
]
'@
$lvRows = @($lvJson | ConvertFrom-Json | ForEach-Object { $_ })
function Invoke-Json { param([string]$Uri) $null = $Uri; return $script:lvRows }
$lv = @(Get-LeverJobs @{ Company = 'Example Fintech'; Token = 'examplefintech' })
Remove-Item Function:\Invoke-Json
Check 'Lever: every row read'                    $lv.Count 4
Check 'Lever: every place, each once'            $lv[0].Location 'Brookfield, WM | Harborview, WM'
Check 'Lever: the pay fields are read'           $lv[0].Pay '$71,500 - $93,500'
Check 'Lever: description, lists and closing text' ($lv[0].Content -like "Keep the servers running.*You bring*Patience*license is required.") $true
Check 'Lever: a rule in the closing text counts' $lv[0].NeedsLicence $true
Check 'Lever: remote goes in front of the place' $lv[1].Location 'Remote | Brookfield, WM'
Check 'Lever: pay in the closing text is found'  $lv[1].Pay '$31.25 to $42.75 per hour'
Check 'Lever: Remote is not said twice'          $lv[2].Location 'United States (Remote)'
Check 'Lever: hourly pay fields'                 $lv[2].Pay '$27.50 - $38.50 per hour'
Check 'Lever: a row with no place or text'       ('{0}|{1}|{2}' -f $lv[3].Title, $lv[3].Location, $lv[3].Pay) 'IT Analyst||'

# ---- PUBLIC BOARD PAGES, added 1.24.0 ------------------------------------------
# When a list API stops answering, the employer's public page is read instead. The
# pages below follow the markup each provider serves; employers and postings are invented.
Write-Host "`n-- Fallback: Greenhouse, Lever and Ashby board pages when the list API fails --"
Check 'slice: brackets inside strings are not counted' (Get-JsonBlock '<script>x={"a":1,"list": [{"t":"a ] \" } b"},{"t":"c"}],"z":[2]}' 'list') '[{"t":"a ] \" } b"},{"t":"c"}]'
Check 'slice: a list cut short is empty'  (Get-JsonBlock '{"list":[{"t":"a"}' 'list') ''
Check 'slice: a missing name is empty'    (Get-JsonBlock '{"other":[1]}' 'list') ''

$ghRow = { param($Id, $Title, $Place) '{"id":' + $Id + ',"title":"' + $Title + '","updated_at":"2026-11-09T10:00:00-05:00","published_at":"2026-11-02T09:00:00-05:00","requisition_id":"Q-' + $Id + '","location":"' + $Place + '","absolute_url":"https://job-boards.greenhouse.io/examplebio/jobs/' + $Id + '"}' }
$ghPage = { param($Page, $Rows) '<html><script>window.__remixContext = {"state":{"jobPosts":{"count":2,"page":' + $Page + ',"total":3,"total_pages":2,"data":[' + ($Rows -join ',') + ']}}};</script></html>' }
$ld = { param($Json) '<html><head><script type="application/ld+json">' + $Json + '</script></head><body>PAGE</body></html>' }
$script:fbPages = @{
    'https://job-boards.greenhouse.io/examplebio' = & $ghPage 1 @((& $ghRow 101 'Systems Administrator' 'Harborview, WM'), (& $ghRow 102 'Caf\u00e9 Lead \u0026 Host' 'Brookfield, WM'))
    'https://job-boards.greenhouse.io/examplebio?page=2' = & $ghPage 2 @((& $ghRow 102 'Caf\u00e9 Lead \u0026 Host' 'Brookfield, WM'), (& $ghRow 103 'IT Analyst' 'Remote'))
    'https://job-boards.greenhouse.io/examplebio/jobs/101' = '<script>x = {"jobPost":{"title":"Systems Administrator","introduction":"\u003cp\u003eWe grow cells.\u003c/p\u003e","content":"\u003cp\u003eRun the servers.\u003c/p\u003e","conclusion":"\u003cp\u003eA valid driver\u0027s license is required.\u003c/p\u003e","pay_ranges":[{"title":"Pay range","min":"$71,500","max":"$93,500","currency_type":"USD"}],"published_at":"2026-11-02T09:00:00-05:00"}}</script>'
    'https://jobs.lever.co/examplefintech' = @"
<div class="posting" data-qa-posting-id="00000000-0000-4000-8000-000000000021"><a class="posting-title" href="x"><h5 data-qa="posting-name">Systems &amp; Network Administrator</h5>
<div class="posting-categories"><span class="display-inline-block small-category-label workplaceTypes">On-site &mdash; </span><span class="sort-by-location posting-category small-category-label location">Brookfield, WM / Harborview, WM</span></div></a></div>
<div class="posting" data-qa-posting-id="00000000-0000-4000-8000-000000000022"><a class="posting-title" href="x"><h5 data-qa="posting-name">Help Desk Lead</h5>
<div class="posting-categories"><span class="display-inline-block small-category-label workplaceTypes">Remote &mdash; </span><span class="sort-by-location posting-category small-category-label location">Brookfield, WM</span></div></a></div>
"@
    'https://jobs.lever.co/examplefintech/00000000-0000-4000-8000-000000000021' = (& $ld '{"@type":"JobPosting","title":"x","datePosted":"2026-11-03","description":"<p>Run the network.</p>"}') -replace 'PAGE', '<div class="section" data-qa="salary-range">$71,500 - $93,500 a year</div>'
    'https://jobs.ashbyhq.com/exampleoutfitters' = '<script>window.__appData = {"organization":{"name":"Example Outfitters"},"jobBoard":{"jobPostings":[{"id":"00000000-0000-4000-8000-000000000031","title":"Endpoint Engineer","locationName":"Harborview, WM","workplaceType":"Remote","secondaryLocations":[{"locationName":"Brookfield, WM"}]},{"id":"00000000-0000-4000-8000-000000000032","title":"IT Analyst","locationName":"Harborview, WM","workplaceType":null,"secondaryLocations":[]}]}};</script>'
    'https://jobs.ashbyhq.com/exampleoutfitters/00000000-0000-4000-8000-000000000031' = & $ld '{"@type":"JobPosting","title":"x","datePosted":"2026-11-04","description":"<p>Manage the laptops.</p>","baseSalary":{"currency":"USD","value":{"minValue":71500,"maxValue":93500,"unitText":"YEAR"}}}'
    'https://jobs.ashbyhq.com/exampleoutfitters/00000000-0000-4000-8000-000000000032' = '<html>nothing here</html>'
}
$script:fbCalls = @(); $script:fbHome = @{}
$UserAgent = 'test'; $script:WebTimeout = @{}
function Invoke-WebRequest {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in, so that no test reaches a real site.')]
    param([string]$Uri, $UserAgent, [switch]$UseBasicParsing)
    $null = $UserAgent, $UseBasicParsing
    $script:fbCalls += $Uri
    if (-not $script:fbPages.ContainsKey($Uri)) { throw "HTTP 404 from the fake site $Uri" }
    $end = if ($script:fbHome.ContainsKey($Uri)) { $script:fbHome[$Uri] } else { $Uri }
    [pscustomobject]@{ BaseResponse = [pscustomobject]@{ ResponseUri = [uri]$end }
                       RawContentStream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($script:fbPages[$Uri])) }
}
function Invoke-WithRetry { param([scriptblock]$Action, [string]$Label) $null = $Label; & $Action }
function Invoke-Json { param([string]$Uri) $null = $Uri; if ($script:fbReply) { return $script:fbReply }; throw 'HTTP 503 from the fake API' }
$script:testLog = @()
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the collector''s own Write-Log; records lines instead of printing them.')]
    param([string]$Message, [string]$Level = 'INFO')
    $script:testLog += "[$Level] $Message"
}
$script:fbReply = $null
$fbGh = @{ Company = 'Example Biotech'; Token = 'examplebio' }; $fbLv = @{ Company = 'Example Fintech'; Token = 'examplefintech' }; $fbAb = @{ Company = 'Example Outfitters'; Board = 'exampleoutfitters' }
$b = @(Get-GreenhouseJobs $fbGh)
Check 'Greenhouse page: every page, each posting once' (($b | ForEach-Object Key) -join ' ') 'Greenhouse|101 Greenhouse|102 Greenhouse|103'
Check 'Greenhouse page: title, place and date' ('{0}|{1}|{2}' -f $b[1].Title, $b[1].Location, $b[1].Posted) ('Caf' + [char]0xE9 + ' Lead & Host|Brookfield, WM|2026-11-02')
Check 'fallback: a warning names the reason and the page' (@($script:testLog | Where-Object { $_ -like '[[]WARN] *Greenhouse Example Biotech : the job list failed (HTTP 503*public board page instead, 3 postings' }).Count) 1
Check 'fallback: text is not fetched with the list' ('{0}|{1}' -f $b[0].Content, $script:fbCalls.Count) '|2'
Add-BoardPageDetail $b[0]
Check 'Greenhouse posting page: text, pay and date' ('{0}|{1}|{2}' -f ($b[0].Content -like 'We grow cells.*Run the servers.*'), $b[0].Pay, $b[0].Posted) 'True|$71,500 - $93,500|2026-11-02'
Check 'Greenhouse posting page: closing text counts' $b[0].NeedsLicence $true

$b = @(Get-LeverJobs $fbLv)
Check 'Lever page: keys'                  (($b | ForEach-Object Key) -join ' ') 'Lever|00000000-0000-4000-8000-000000000021 Lever|00000000-0000-4000-8000-000000000022'
Check 'Lever page: title and every place' ('{0}|{1}' -f $b[0].Title, $b[0].Location) 'Systems & Network Administrator|Brookfield, WM | Harborview, WM'
Check 'Lever page: remote'                $b[1].Location 'Remote | Brookfield, WM'
Add-BoardPageDetail $b[0]
Check 'Lever posting page: text, pay and date' ('{0}|{1}|{2}' -f $b[0].Content, $b[0].Pay, $b[0].Posted) 'Run the network.|$71,500 - $93,500|2026-11-03'

$b = @(Get-AshbyJobs $fbAb)
Check 'Ashby page: keys'                  (($b | ForEach-Object Key) -join ' ') 'Ashby|00000000-0000-4000-8000-000000000031 Ashby|00000000-0000-4000-8000-000000000032'
Check 'Ashby page: places and address'    ('{0}|{1}' -f $b[0].Location, $b[0].Url) 'Remote | Harborview, WM | Brookfield, WM|https://jobs.ashbyhq.com/exampleoutfitters/00000000-0000-4000-8000-000000000031'
Add-BoardPageDetail $b[0]
Check 'Ashby posting page: text, pay and date' ('{0}|{1}|{2}' -f ($b[0].Content -like '*Manage the laptops.'), $b[0].Pay, $b[0].Posted) 'True|$71,500 - $93,500 per year|2026-11-04'
$script:testLog = @()
Add-BoardPageDetail $b[1]
Check 'posting page with no text is a warning' (@($script:testLog | Where-Object { $_ -like '[[]WARN] *had no posting text*' }).Count) 1

$fbTry = { param([scriptblock]$Run) try { $null = & $Run; 'returned' } catch { $_.Exception.Message } }
$script:fbHome['https://job-boards.greenhouse.io/examplebio'] = 'https://careers.example.test/jobs'
$script:testLog = @()
Check 'fallback: an employer''s own site is not read, the first error stands' (& $fbTry { Get-GreenhouseJobs $fbGh }) 'HTTP 503 from the fake API'
Check 'fallback: the log says where the page went' (@($script:testLog | Where-Object { $_ -like '*could not be read either (the page sends visitors to careers.example.test)*' }).Count) 1
$script:fbHome = @{}
$script:fbPages['https://jobs.lever.co/examplefintech'] = '<html>We have no openings.</html>'
Check 'Lever page: no rows is a failure, not an empty board' (& $fbTry { Get-LeverJobs $fbLv }) 'HTTP 503 from the fake API'
$script:fbPages.Remove('https://job-boards.greenhouse.io/examplebio?page=2')
$script:testLog = @()
Check 'Greenhouse page: a failed later page keeps the rest' @(Get-GreenhouseJobs $fbGh).Count 2
Check 'Greenhouse page: and says what is missing' (@($script:testLog | Where-Object { $_ -like '[[]WARN] *board says 3 postings but 2 were read' }).Count) 1
$script:fbReply = 'an error page'
Check 'Greenhouse: a reply that is not a job list falls back' @(Get-GreenhouseJobs $fbGh).Count 2
Check 'Lever: a reply that is not a job list fails'    (& $fbTry { Get-LeverJobs $fbLv }) 'the API answered with no jobs list'
$script:fbReply = [pscustomobject]@{ ok = $false; error = 'Document not found' }
Check 'Lever: an error object is not a posting'        (& $fbTry { Get-LeverJobs $fbLv }) 'the API answered with no jobs list'
$script:fbCalls = @(); $script:fbReply = [pscustomobject]@{ jobs = @() }
Check 'fallback: an empty list that answered is believed' ('{0}|{1}' -f @(Get-GreenhouseJobs $fbGh).Count, $script:fbCalls.Count) '0|0'
$script:fbReply = [pscustomobject]@{ jobs = @(
    [pscustomobject]@{ id = 201; title = 'Systems Administrator'; updated_at = '2026-11-09T10:00:00-05:00'; first_published = '2026-06-03T09:00:00-04:00'
        content = '&lt;p&gt;Run the &lt;strong&gt;servers&lt;/strong&gt; &amp;amp; racks.&lt;/p&gt;&lt;p&gt;A valid &lt;b&gt;driver&#39;s&lt;/b&gt; license is required.&lt;/p&gt;' }
    [pscustomobject]@{ id = 202; title = 'IT Analyst'; updated_at = '2026-11-09T10:00:00-05:00'; first_published = $null; content = '' }) }
$b = @(Get-GreenhouseJobs $fbGh)
Check 'Greenhouse list: first published, not last edited' $b[0].Posted '2026-06-03'
Check 'Greenhouse list: last edit when no first date' $b[1].Posted '2026-11-09'
Check 'Greenhouse list: text without tags' ($b[0].Content -replace '\s+', ' ') "Run the servers & racks. A valid driver's license is required."
Check 'Greenhouse list: a phrase split by a tag is read' $b[0].NeedsLicence $true
Remove-Item Function:\Invoke-Json, Function:\Write-Log, Function:\Invoke-WebRequest, Function:\Invoke-WithRetry

# ---- JOBVITE, added 1.19.0 ---------------------------------------------------
# Fixtures follow the markup two real boards serve, with invented employers and
# postings: one lays its rows out as a table, the other as blocks, and only the
# jv-job-list-* class names are shared.
Write-Host "`n-- Jobvite: search pages in two layouts, paging, posting page, failover --"
$jvTable = @'
<table class="jv-job-list jv-search-list"><thead><tr><th scope="col">Job listing</th></tr></thead><tbody>
<tr><td class="jv-job-list-name">
  <a href="/examplelaw/job/oAbC1fwV">Systems Administrator</a>
</td>
<td class="jv-job-list-location">
Remote<span>,</span>
        <div class="jv-meta">
            4 Locations
        </div>
</td></tr>
<tr><td class="jv-job-list-name"><a href="/examplelaw/job/oABC1fwV">IT Support &amp; Training Specialist</a></td>
<td class="jv-job-list-location">
Hybrid Remote<span>,</span>
            Harborview,
            Westmark
</td></tr>
<tr><td class="jv-job-list-name"><a href="/examplelaw/job/oAbC1fwV">Systems Administrator</a></td><td class="jv-job-list-location">Remote</td></tr>
<tr><td class="jv-job-list-name"><a href="/otherfirm/job/oZZZ1fwV">Elsewhere</a></td><td class="jv-job-list-location">Remote</td></tr>
</tbody></table>
<div class="jv-pagination"><div class="jv-pagination-text">
1-2 of 3        </div>
<a href="/examplelaw/search/?p=1" class="jv-pagination-next">
Next <i class="icon icon-arrow3"></i></a></div>
'@
$jvBlocks = @'
<div class="jv-job-item" onclick="window.location.href='/examplelaw/job/oDeF2fw1'">
  <div class="jv-job-list-name">
     <a href="/examplelaw/job/oDeF2fw1">Network Engineer</a>
  </div>
  <div class="jv-job-list-location">
            Harborview,
            Westmark
        &mdash;
        Example Operations Center
  </div>
  <div class="arrow"></div>
</div>
<div class="jv-pagination"><div class="jv-pagination-text">
3-3 of 3        </div></div>
'@
$jvPost = @'
<html><body><script type="application/ld+json">
{ "@context": "http://schema.org", "@type": "JobPosting", "datePosted": "2026-11-12",
  "description": "<p>Run Intune &amp; Entra ID.</p><p>Bachelor's degree or equivalent experience.</p>",
  "identifier": "oAbC1fwV", "title": "Systems Administrator", "jobLocationType": "TELECOMMUTE",
  "jobLocation": [
    { "@type": "Place", "address": { "addressLocality": "Harborview", "addressRegion": "Westmark", "addressCountry": "United States" } },
    { "@type": "Place", "address": { "addressLocality": "Northport", "addressRegion": "", "addressCountry": "Eastland" } } ],
  "baseSalary": { "@type": "MonetaryAmount", "currency": "USD", "value": { "minValue": "88000", "maxValue": "104000", "unitText": "Annually" } } }
</script>
<h2 class="jv-header">
     Systems Administrator </h2>
<p class="jv-job-detail-meta">Professional Staff<span class='jv-inline-separator'></span>Remote<span>,</span> Harborview, Westmark</p>
<div class="jv-job-detail-description" ng-non-bindable><h3>Description</h3><div><p>Run Intune &amp; Entra ID.</p></div></div>
</body></html>
'@

Check 'JV board name trimmed'         (Get-JobviteBoard @{ Board = ' examplelaw ' }) 'examplelaw'
$jvBad = try { Get-JobviteBoard @{ Board = 'example/../x' }; 'accepted' } catch { 'refused' }
Check 'JV board name with a slash refused' $jvBad 'refused'
$jvNone = try { Get-JobviteBoard @{ Company = 'x' }; 'accepted' } catch { 'refused' }
Check 'JV missing board refused'      $jvNone 'refused'

$jt = ConvertFrom-JobviteList $jvTable 'examplelaw'
Check 'JV table: rows, repeat and other board left out' (($jt.Jobs | ForEach-Object Title) -join ', ') 'Systems Administrator, IT Support & Training Specialist'
Check 'JV table: ids differ by case only' (($jt.Jobs | ForEach-Object Id) -join ',') 'oAbC1fwV,oABC1fwV'
Check 'JV table: remote in several places' $jt.Jobs[0].Location 'Remote | 4 Locations'
Check 'JV table: hybrid is its place'  $jt.Jobs[1].Location 'Harborview, Westmark'
Check 'JV table: count and next page'  ('{0}|{1}' -f $jt.Total, $jt.Next) '3|/examplelaw/search/?p=1'
$jb = ConvertFrom-JobviteList $jvBlocks 'examplelaw'
Check 'JV blocks: row read'            ('{0}|{1}' -f $jb.Jobs[0].Id, $jb.Jobs[0].Title) 'oDeF2fw1|Network Engineer'
Check 'JV blocks: site name dropped'   $jb.Jobs[0].Location 'Harborview, Westmark'
Check 'JV blocks: last page has no next' $jb.Next ''
Check 'JV list: next page of another board not followed' (ConvertFrom-JobviteList ($jvTable -replace '/examplelaw/search/', '/otherfirm/search/') 'examplelaw').Next ''
Check 'JV list: row without a place'   (ConvertFrom-JobviteList '<td class="jv-job-list-name"><a href="/examplelaw/job/o1">Clerk</a></td>' 'examplelaw').Jobs[0].Location ''
# 1.23.6: on some boards the row itself is the link, around the title and the place.
$jvLinked = @'
<ul class="list-unstyled"><li class="row"><a href="/examplelaw/job/oLnK1fwA" class="flex-row">
  <div class="jv-job-list-name"> Help Desk Analyst &amp; Trainer </div>
  <div class="flex-col"><div class="jv-job-list-location"> Harborview<span>,</span> Westmark </div><div class="jv-job-type"> Full-Time </div></div></a></li>
<li class="row"><a href="/examplelaw/job/oLnK1fwB" class="flex-row"><div class="jv-job-list-name"> Paralegal </div>
  <div class="ml-auto jv-job-list-location"> Hybrid Remote<span>,</span> <div class="jv-meta"> 2 Locations </div></div></a></li>
<li class="row"><a href="/examplelaw/job/oLnK1fwC" class="flex-row"><div class="jv-job-list-name"> Clerk </div></a></li>
<li class="row"><a href="/otherfirm/job/oLnK1fwD" class="flex-row"><div class="jv-job-list-name"> Elsewhere </div></a></li></ul>
<a href="/examplelaw/job/oLnK1fwE">Featured</a><div class="jv-pagination-text"> 1-3 of 3 </div>
'@
$jl = ConvertFrom-JobviteList $jvLinked 'examplelaw'
Check 'JV linked rows: titles'         (($jl.Jobs | ForEach-Object Title) -join ', ') 'Help Desk Analyst & Trainer, Paralegal, Clerk'
Check 'JV linked rows: places, job type left out' (($jl.Jobs | ForEach-Object Location) -join ' / ') 'Harborview, Westmark / 2 Locations / '
Check 'JV linked rows: ids and count'  ('{0}|{1}' -f (($jl.Jobs | ForEach-Object Id) -join ','), $jl.Total) 'oLnK1fwA,oLnK1fwB,oLnK1fwC|3'
Check 'JV list: empty page'            ((ConvertFrom-JobviteList '' 'examplelaw').Jobs.Count) 0
Check 'JV place: count with a site name' (ConvertTo-JobvitePlace '<div class="jv-meta">2 Locations</div> Operations Center') '2 Locations'
Check 'JV place: count passes the screen' (Test-LocationMatch (ConvertTo-JobvitePlace 'Hybrid Remote<span>,</span><div>4 Locations</div>')).Ok $true
Check 'JV place: remote with a country' (ConvertTo-JobvitePlace 'Remote<span>,</span> United States') 'Remote | United States'
Check 'JV place: remote alone'         (ConvertTo-JobvitePlace 'Remote') 'Remote'

Check 'JV pay: yearly'                 (ConvertTo-JobvitePay '88000' '104000' 'Annually' 'USD') '$88,000 - $104,000'
Check 'JV pay: hourly rate marked Annually' (ConvertTo-JobvitePay '23.15' '34.65' 'Annually' 'USD') '$23.15 - $34.65 per hour'
Check 'JV pay: hourly'                 (ConvertTo-JobvitePay '30' '41.5' 'Hourly' '') '$30.00 - $41.50 per hour'
Check 'JV pay: blank fields'           (ConvertTo-JobvitePay '' '' '' '') ''

$jp = ConvertFrom-JobvitePage $jvPost
Check 'JV page: title and date'        ('{0}|{1}' -f $jp.Title, $jp.Posted) 'Systems Administrator|2026-11-12'
Check 'JV page: every place, remote in front' $jp.Location 'Remote | Harborview, Westmark | Northport, Eastland'
Check 'JV page: pay fields'            $jp.Pay '$88,000 - $104,000'
Check 'JV page: text'                  ($jp.Content -like 'Run Intune & Entra ID.*') $true
Check 'JV page: hybrid outranks telecommute' (ConvertFrom-JobvitePage ($jvPost -replace '>Remote<span>', '>Hybrid Remote<span>')).Location 'Harborview, Westmark | Northport, Eastland'
$jf = ConvertFrom-JobvitePage ($jvPost -replace '"@context"', '"@context')
Check 'JV page: bad block, page markup read' ('{0}|{1}|{2}' -f $jf.Title, $jf.Location, ($jf.Content -like '*Run Intune & Entra ID.*')) 'Systems Administrator|Remote|True'
Check 'JV page: nothing there is null' ($null -eq (ConvertFrom-JobvitePage '<html>none</html>')) $true

$script:testLog = @()
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the collector''s own Write-Log; records lines instead of printing them.')]
    param([string]$Message, [string]$Level = 'INFO')
    $script:testLog += "[$Level] $Message"
}
$script:jvCalls = @(); $script:jvMode = 'ok'
function Invoke-Html { param([string]$Uri)
    $script:jvCalls += $Uri
    if ($Uri -like '*/search?p=0') {
        if ($script:jvMode -in 'down', 'gone') { throw 'HTTP 500 from the fake search' }
        if ($script:jvMode -eq 'empty') { return '<html></html>' }
        return $jvTable
    }
    if ($Uri -like '*/search/?p=1') { if ($script:jvMode -eq 'short') { throw 'HTTP 502 from the fake search' } else { return $jvBlocks } }
    if ($Uri -like '*/jobs') { if ($script:jvMode -eq 'down') { return $jvBlocks } else { return '<html></html>' } }
    if ($Uri -clike '*/job/oAbC1fwV') { return $jvPost }
    throw "HTTP 404 from the fake page $Uri"
}
$script:Throttle = 0
$jvSrc = @{ Company = 'Example Law Group'; Board = 'examplelaw' }
$jv = @(Get-JobviteJobs $jvSrc)
Check 'JV: both pages read'            $jv.Count 3
Check 'JV: follows the next link'      ($script:jvCalls -join ' ') 'https://jobs.jobvite.com/examplelaw/search?p=0 https://jobs.jobvite.com/examplelaw/search/?p=1'
Check 'JV: key and link'               ('{0} {1}' -f $jv[0].Key, $jv[0].Url) 'Jobvite|oAbC1fwV https://jobs.jobvite.com/examplelaw/job/oAbC1fwV'
Check 'JV: counts match, no warning'   (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') }).Count) 0

Add-JobviteDetail $jv[0]
Check 'JV detail: places replace the count' $jv[0].Location 'Remote | Harborview, Westmark | Northport, Eastland'
Check 'JV detail: date and pay'        ('{0}|{1}' -f $jv[0].Posted, $jv[0].Pay) '2026-11-12|$88,000 - $104,000'
Check 'JV detail: degree read'         $jv[0].Degree 'equivalency'
Add-JobviteDetail $jv[2]
Check 'JV detail: failure is a warning' (@($script:testLog | Where-Object { $_ -like '[[]WARN]*detail fetch failed for Example Law Group / Network Engineer*' }).Count) 1
Check 'JV detail: failure keeps row'   $jv[2].Location 'Harborview, Westmark'

$script:jvMode = 'short'; $script:testLog = @()
Check 'JV: later page fails, rows kept' (@(Get-JobviteJobs $jvSrc).Count) 2
Check 'JV: later page failure warned'  (@($script:testLog | Where-Object { $_ -like '[[]WARN]*search page 2 failed*keeping the 2 postings*' }).Count) 1
Check 'JV: short count warned'         (@($script:testLog | Where-Object { $_ -like '[[]WARN]*says 3 postings but 2 were read*' }).Count) 1
$script:jvMode = 'down'; $script:testLog = @()
Check 'JV failover: jobs page read'    ((@(Get-JobviteJobs $jvSrc) | ForEach-Object Title) -join ',') 'Network Engineer'
Check 'JV failover: warned'            (@($script:testLog | Where-Object { $_ -like '[[]WARN]*search failed (HTTP 500*may leave postings out*' }).Count) 1
$script:jvMode = 'gone'
$jvGone = try { $null = Get-JobviteJobs $jvSrc; 'returned' } catch { 'threw' }
Check 'JV: search down and no jobs page fails loudly' $jvGone 'threw'
$script:jvMode = 'empty'; $script:testLog = @()
Check 'JV: empty board is no postings' (@(Get-JobviteJobs $jvSrc).Count) 0
Check 'JV: empty board is a warning'   (@($script:testLog | Where-Object { $_ -like '[[]WARN]*list no postings; check the board name*' }).Count) 1
Remove-Item Function:\Invoke-Html, Function:\Write-Log

# ---- SUCCESSFACTORS, added 1.20.0 --------------------------------------------
# Fixtures follow the markup a real career site serves, with an invented employer:
# rows that repeat the title and place for phones, a label with the total, and a
# posting page in microdata whose fields sit in labelled layout tokens.
Write-Host "`n-- SuccessFactors: search rows, paging, posting page, sitemap failover --"
$sfRow = { param($id, $title, $loc, $date) @"
<tr class="data-row"><td class="colTitle" headers="hdrTitle"><span class="jobTitle hidden-phone">
 <a href="/job/Harborview-$($title -replace '[^A-Za-z]+','-')-WM-00001/$id/" class="jobTitle-link">$title</a></span>
 <div class="jobdetail-phone visible-phone"><span class="jobTitle visible-phone"><a class="jobTitle-link" href="/job/Harborview-x/$id/">$title</a></span>
 <span class="jobLocation visible-phone">
        <span class="jobLocation">
            $loc
        </span></span><span class="jobDate visible-phone">$date
 </span></div></td>
 <td class="colLocation hidden-phone"><span class="jobLocation">$loc</span></td><td class="colDate"><span class="jobDate">$date</span></td></tr>
"@ }
$sfLabel = { param($a, $b, $n) "<span class=""paginationLabel"" aria-label=""Results"">Results <b>$a &#8211; $b</b> of <b>$n</b></span>" }
$sfList1 = (& $sfLabel 1 2 3) + '<table id="searchresults"><tr id="search-results-header"><th>Title</th></tr>' +
    (& $sfRow '1400000101' 'Systems Administrator' 'Harborview, WM, US, 00001 <small class="nobr">+1 more&hellip;</small>' 'Dec 3, 2026') +
    (& $sfRow '1400000102' 'Network &amp; Telecom Engineer' 'Brookfield, WM, US, 00002' 'Nov 29, 2026') + '</table>'
$sfList2 = (& $sfLabel 3 3 3) + '<table>' + (& $sfRow '1400000103' 'Line Worker' 'Northport, EA, 00003' '03.12.2026') + '</table>'
$sfPage = @'
<div class="jobDisplayShell" itemscope itemtype="http://schema.org/JobPosting"><meta itemprop="addressLocality" content="Brookfield"><meta itemprop="addressRegion" content="WM"><meta itemprop="datePosted" content="Thu Dec 03 08:00:00 UTC 2026">
<div class="joblayouttoken"><h1><span lang="en-US" itemprop="title" data-careersite-propertyid="title">Systems Administrator
</span></h1></div>
<div class="joblayouttoken"><span class="joblayouttoken-label">Location: </span><span data-careersite-propertyid="location">
 <p id="job-location"><span class="jobGeoLocation">Harborview, WM, US, 00001
 </span><span class="jobGeoLocation">
   <span class="jobGeoLocationPin glyphicon" aria-hidden="true"></span>Brookfield, WM, US, 00002
 </span></p></span></div>
<div class="joblayouttoken"><span class="joblayouttoken-label">Remote and Hybrid Work: </span> <span data-careersite-propertyid="customfield2">Hybrid (WM Based)
</span></div>
<div class="joblayouttoken"><span itemprop="description" data-careersite-propertyid="description"><span class="jobdescription"><p>Run <span>Intune</span> &amp; Entra ID.</p><p>Pay range: $91,700.00 - $148,300.00</p></span></span></div>
<div class="applylink pull-right"><a>Apply now</a></div></div><div id="footer">Footer text</div>
'@
$sfMap = '<urlset><url><loc>https://jobs.energy.example.com/job/Harborview-Systems-Administrator-WM-00001/1400000101/</loc></url>' +
    '<url><loc>https://jobs.energy.example.com/job/Harborview-Systems-Administrator-WM-00001/1400000101/</loc></url>' +
    '<url><loc>https://jobs.energy.example.com/job/Gone/1400000109/</loc></url><url><loc>https://jobs.energy.example.com/go/IT/77/</loc></url>' +
    '<url><loc>https://elsewhere.example.com/job/Other/1400000110/</loc></url></urlset>'
$sfItem = { param($id, $title, $loc, $text, $path = '/job/Harborview-x') "<item><title>$title ($loc)</title><description><![CDATA[$text]]></description><link>https://jobs.energy.example.com$path/$id/</link><g:id>$id</g:id><g:location>$loc</g:location></item>" }
$sfFeed = '<?xml version="1.0"?><rss version="2.0"><channel><title>Jobs</title>' +
    (& $sfItem '1400000101' 'Systems Administrator' 'Harborview, WM, US, 00001' '&lt;p&gt;Run Intune &amp;amp; Entra ID.&lt;/p&gt;&lt;p&gt;Pay range: $91,700.00 - $148,300.00&lt;/p&gt;') +
    (& $sfItem '1400000101' 'Systems Administrator' 'Harborview, WM, US, 00001' 'again') +
    (& $sfItem '1400000104' 'Network &amp; Telecom Engineer (Nights)' 'Brookfield, WM, US' 'Uses the &lt;link&gt; tag.' '/ExampleGas/job/Brookfield-R&amp;D') +
    ((& $sfItem '1400000110' 'Other' 'Harborview, WM, US' 'x') -replace 'jobs\.energy', 'elsewhere') + '</channel></rss>'

Check 'SF base cut to the host'        (Get-SuccessFactorsBase @{ BaseUrl = ' https://Jobs.Energy.example.com/search/?q=x ' }) 'https://jobs.energy.example.com'
$sfBad = try { Get-SuccessFactorsBase @{ BaseUrl = 'http://jobs.energy.example.com' }; 'accepted' } catch { 'refused' }
Check 'SF base must be https'          $sfBad 'refused'
$sfNone = try { Get-SuccessFactorsBase @{ Company = 'x' }; 'accepted' } catch { 'refused' }
Check 'SF missing base refused'        $sfNone 'refused'
Check 'SF place: US city'              (ConvertTo-SuccessFactorsPlace 'Harborview, WM, US, 98005') 'Harborview, WM'
Check 'SF place: abroad keeps country' (ConvertTo-SuccessFactorsPlace 'Northport, EA, N1 9GU') 'Northport, EA'
Check 'SF place: country code after a region is spelled out' (ConvertTo-SuccessFactorsPlace 'Eastport, WM, CA, T6B 2T4') 'Eastport, WM, Canada'
Check 'SF place: more places counted'  (ConvertTo-SuccessFactorsPlace 'Harborview, WM, US, 98005 +7 more') 'Harborview, WM | 7 more'
Check 'SF place: more places pass the screen' (Test-LocationMatch (ConvertTo-SuccessFactorsPlace 'Nowhereville, ZZ, US +1 more')).Ok $true
Check 'SF date: list form'             (ConvertTo-SuccessFactorsDate 'Dec 3, 2026') '2026-12-03'
Check 'SF date: microdata form'        (ConvertTo-SuccessFactorsDate 'Thu Dec 03 08:00:00 UTC 2026') '2026-12-03'
Check 'SF date: other order not guessed' (ConvertTo-SuccessFactorsDate '03/12/2026') ''

$sl = ConvertFrom-SuccessFactorsList $sfList1
Check 'SF list: rows once each'        (($sl.Jobs | ForEach-Object Title) -join ', ') 'Systems Administrator, Network & Telecom Engineer'
Check 'SF list: total from the label'  $sl.Total 3
Check 'SF list: place and date'        ('{0}|{1}' -f $sl.Jobs[0].Location, $sl.Jobs[0].Posted) 'Harborview, WM | 1 more|2026-12-03'
Check 'SF list: id and path'           ('{0} {1}' -f $sl.Jobs[1].Id, $sl.Jobs[1].Path) '1400000102 /job/Harborview-Network-amp-Telecom-Engineer-WM-00001/1400000102/'
Check 'SF list: brand in front of the path' (ConvertFrom-SuccessFactorsList ($sfList1 -replace 'href="/job/', 'href="/ExampleGas/job/')).Jobs[1].Path '/ExampleGas/job/Harborview-Network-amp-Telecom-Engineer-WM-00001/1400000102/'
Check 'SF list: empty page'            ((ConvertFrom-SuccessFactorsList '').Jobs.Count) 0

$sp = ConvertFrom-SuccessFactorsPage $sfPage
Check 'SF page: title and date'        ('{0}|{1}' -f $sp.Title, $sp.Posted) 'Systems Administrator|2026-12-03'
Check 'SF page: every place, hybrid is not remote' $sp.Location 'Harborview, WM | Brookfield, WM'
Check 'SF page: text past inner spans, no footer' ($sp.Content -like 'Run Intune & Entra ID.*148,300.00' -and $sp.Content -notlike '*Apply now*') $true
Check 'SF page: remote field in front' (ConvertFrom-SuccessFactorsPage ($sfPage -replace 'Hybrid \(WM Based\)', 'Remote')).Location 'Remote | Harborview, WM | Brookfield, WM'
Check 'SF page: place from microdata'  (ConvertFrom-SuccessFactorsPage ($sfPage -replace 'class="jobGeoLocation"', 'class="x"')).Location 'Brookfield, WM'
Check 'SF page: no text is null'       ($null -eq (ConvertFrom-SuccessFactorsPage '<span itemprop="title">A</span>')) $true
Check 'SF sitemap: postings on the site, once each' ((Get-SuccessFactorsSitemapPath $sfMap 'https://jobs.energy.example.com') -join ' ') '/job/Harborview-Systems-Administrator-WM-00001/1400000101/ /job/Gone/1400000109/'

$ff = @(ConvertFrom-SuccessFactorsFeed $sfFeed 'https://jobs.energy.example.com')
Check 'SF feed: postings on the site, once each, place off the title' (($ff | ForEach-Object Title) -join ', ') 'Systems Administrator, Network & Telecom Engineer (Nights)'
Check 'SF feed: place and id'          ('{0}|{1}' -f $ff[0].Location, $ff[0].Id) 'Harborview, WM|1400000101'
Check 'SF feed: text unescaped twice'  ($ff[0].Content -like 'Run Intune & Entra ID.*148,300.00' -and $ff[0].Content -notlike '*<*') $true
Check 'SF feed: brand path, decoded'   $ff[1].Path '/ExampleGas/job/Brookfield-R&D/1400000104/'
Check 'SF feed: address-only sitemap is not a feed' (@(ConvertFrom-SuccessFactorsFeed $sfMap 'https://jobs.energy.example.com').Count) 0

$script:testLog = @()
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the collector''s own Write-Log; records lines instead of printing them.')]
    param([string]$Message, [string]$Level = 'INFO')
    $script:testLog += "[$Level] $Message"
}
$script:sfCalls = @(); $script:sfMode = 'ok'
function Invoke-Html { param([string]$Uri)
    $script:sfCalls += $Uri
    if ($Uri -like '*/search/*') {
        if ($script:sfMode -eq 'down') { throw 'HTTP 500 from the fake search' }
        if ($script:sfMode -in 'empty', 'tiles') { return '<html></html>' }
        if ($script:sfMode -eq 'downfeed') { throw 'HTTP 500 from the fake search' }
        if ($script:sfMode -eq 'shortfeed' -and $Uri -like '*startrow=2') { throw 'HTTP 502 from the fake search' }
        if ($script:sfMode -eq 'shortdead' -and $Uri -like '*startrow=2') { throw 'HTTP 502 from the fake search' }
        if ($Uri -like '*startrow=0') { if ($script:sfMode -eq 'nolabel') { return ($sfList1 -replace 'paginationLabel', 'x') } else { return $sfList1 } }
        if ($script:sfMode -eq 'short') { throw 'HTTP 502 from the fake search' }
        if ($Uri -like '*startrow=2') { return ($sfList2 -replace $(if ($script:sfMode -eq 'nolabel') { 'paginationLabel' } else { '^$' }), 'x') }
        return '<html></html>'
    }
    if ($Uri -like '*/sitemap.xml' -and $script:sfMode -eq 'shortdead') { throw 'HTTP 503 from the fake sitemap' }
    if ($Uri -like '*/sitemap.xml' -and $script:sfMode -in 'tiles', 'downfeed', 'shortfeed') { return $sfFeed }
    if ($Uri -like '*/1400000104/') { return '<html>built in the browser</html>' }
    if ($Uri -like '*/sitemap.xml') { if ($script:sfMode -eq 'empty') { return '<urlset></urlset>' } else { return $sfMap } }
    if ($Uri -like '*/1400000101/') { return $sfPage }
    throw "HTTP 404 from the fake page $Uri"
}
$script:Throttle = 0
$sfSrc = @{ Company = 'Example Energy'; BaseUrl = 'https://jobs.energy.example.com' }
$sf = @(Get-SuccessFactorsJobs $sfSrc)
Check 'SF: both pages read'            $sf.Count 3
Check 'SF: pages asked for by row'     (($script:sfCalls | ForEach-Object { $_ -replace '^.*startrow=', '' }) -join ',') '0,2'
Check 'SF: key and link'               ('{0} {1}' -f $sf[0].Key, $sf[0].Url) 'SuccessFactors|1400000101 https://jobs.energy.example.com/job/Harborview-Systems-Administrator-WM-00001/1400000101/'
Check 'SF: unread date left blank'     $sf[2].Posted ''
Check 'SF: counts match, no warning'   (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') }).Count) 0
Add-SuccessFactorsDetail $sf[0]
Check 'SF detail: places replace the count' $sf[0].Location 'Harborview, WM | Brookfield, WM'
Check 'SF detail: pay from the text'   $sf[0].Pay '$91,700.00 - $148,300.00'
Add-SuccessFactorsDetail $sf[1]
Check 'SF detail: failure is a warning' (@($script:testLog | Where-Object { $_ -like '[[]WARN]*detail fetch failed for Example Energy / Network*' }).Count) 1
Check 'SF detail: failure keeps row'   $sf[1].Location 'Brookfield, WM'

$script:sfMode = 'nolabel'; $script:testLog = @()
Check 'SF: no total, reads until a page adds nothing' (@(Get-SuccessFactorsJobs $sfSrc).Count) 3
$script:sfMode = 'short'; $script:testLog = @()
Check 'SF: later page fails, rows kept' (@(Get-SuccessFactorsJobs $sfSrc).Count) 2
Check 'SF: later page failure warned'  (@($script:testLog | Where-Object { $_ -like '[[]WARN]*from row 2 failed*keeping the 2 postings*' }).Count) 1
$script:sfMode = 'down'; $script:testLog = @()
$sfF = @(Get-SuccessFactorsJobs $sfSrc)
Check 'SF failover: posting from its page' ('{0}|{1}|{2}' -f $sfF.Count, $sfF[0].Title, ($sfF[0].Content -like 'Run Intune*')) '1|Systems Administrator|True'
Check 'SF failover: warned, with the page that did not load' (@($script:testLog | Where-Object { $_ -like '[[]WARN]*search failed (HTTP 500*' -or $_ -like '[[]WARN]*/job/Gone/1400000109/ did not load*' }).Count) 2
$script:sfMode = 'empty'; $script:testLog = @()
Check 'SF: empty site is no postings'  (@(Get-SuccessFactorsJobs $sfSrc).Count) 0
Check 'SF: empty site is a warning'    (@($script:testLog | Where-Object { $_ -like '[[]WARN]*check BaseUrl*' }).Count) 1
$script:sfMode = 'tiles'; $script:testLog = @(); $script:sfCalls = @()
$sfT = @(Get-SuccessFactorsJobs $sfSrc)
Check 'SF feed: read when the search page has no rows, two requests' ('{0}|{1}' -f $sfT.Count, $script:sfCalls.Count) '2|2'
Check 'SF feed: another layout is not a warning' (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') }).Count) 0
Check 'SF feed: link and pay'          ('{0} {1}' -f $sfT[0].Url, $sfT[0].Pay) 'https://jobs.energy.example.com/job/Harborview-x/1400000101/ $91,700.00 - $148,300.00'
Add-SuccessFactorsDetail $sfT[0]
Check 'SF feed: page adds the date and other places' ('{0}|{1}' -f $sfT[0].Posted, $sfT[0].Location) '2026-12-03|Harborview, WM | Brookfield, WM'
Add-SuccessFactorsDetail $sfT[1]
Check 'SF feed: unreadable page keeps the feed text' ('{0}|{1}' -f $sfT[1].Content, $sfT[1].Location) 'Uses the tag.|Brookfield, WM'
$script:sfMode = 'downfeed'; $script:testLog = @()
Check 'SF feed: stands in for a failed search' (@(Get-SuccessFactorsJobs $sfSrc).Count) 2
Check 'SF feed: failed search is a warning' (@($script:testLog | Where-Object { $_ -like '[[]WARN]*HTTP 500*job feed*' }).Count) 1
$script:sfMode = 'shortfeed'; $script:testLog = @()
Check 'SF feed: fills in after a later page fails' ((@(Get-SuccessFactorsJobs $sfSrc) | ForEach-Object ReqId) -join ',') '1400000101,1400000102,1400000104'
$script:sfMode = 'shortdead'; $script:testLog = @()
Check 'SF: later page and sitemap both fail, rows kept' (@(Get-SuccessFactorsJobs $sfSrc).Count) 2
Remove-Item Function:\Invoke-Html, Function:\Write-Log

# ---- ORACLE, added 1.21.0 ----------------------------------------------------
# Replies follow the shape six real career sites gave, with invented employers: a
# page whose base tag names the API host and the number, a list that serves fewer
# rows than it was asked for, and employers' own labelled fields.
Write-Host "`n-- Oracle: site page, list paging, places, own fields, failover --"
$orHtml = '<html><head><title>Example Hospital</title><base href="/en/sites/jobsearch"  data-apibaseurl="https://abcd.fa.us2.oraclecloud.com:443" data-fahosturl="" data-sitenumber="CX_3002" data-x="1"></head></html>'
$orRow = { param($id, $title, $loc, $more, $type) [pscustomobject]@{ Id = $id; Title = $title; PostedDate = '2026-12-23'; PrimaryLocation = $loc
    WorkplaceTypeCode = $type; secondaryLocations = @($more | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ Name = $_; CountryCode = 'US' } }) } }
$orReply = { param($rows, $total, $limit) [pscustomobject]@{ items = @([pscustomobject]@{ TotalJobsCount = $total; Limit = $limit; requisitionList = @($rows) }); count = 1 } }
$orList1 = & $orReply @((& $orRow '9355' 'Systems &amp; Network Administrator' 'Harborview, WM, United States' @('Brookfield, WM, United States', 'Harborview, WM, United States') 'ORA_HYBRID'),
    (& $orRow 'W739158' 'Endpoint Engineer' 'Brookfield, WM, United States' $null 'ORA_REMOTE'), (& $orRow '' 'No id' 'x' $null $null), (& $orRow '9' '' 'x' $null $null)) 5 3
$orList2 = & $orReply @((& $orRow '9355' 'Systems &amp; Network Administrator' 'Harborview, WM, United States' $null $null), (& $orRow '9360' 'Clerk' 'United States' $null $null)) 5 3
$orDetail = [pscustomobject]@{ items = @([pscustomobject]@{ Id = '9355'; WorkplaceTypeCode = $null; StudyLevel = "Bachelor's Degree or equivalent"
    ExternalDescriptionStr = '<p>Run <b>Intune</b> &amp; Entra ID.</p>'; ExternalResponsibilitiesStr = ''; ExternalQualificationsStr = 'Five years.'
    CorporateDescriptionStr = '<div>About us: a $1,000,000 - $2,000,000 grant.</div>'; InternalQualificationsStr = 'Staff only.'; ShortDescriptionStr = 'Short.'
    requisitionFlexFields = @([pscustomobject]@{ Prompt = 'Pay Range'; Value = '$49.30 - $63.85 per hour' }, [pscustomobject]@{ Prompt = 'Remote or Onsite'; Value = 'Onsite' }, [pscustomobject]@{ Prompt = 'Union Status'; Value = $null }) }) }

$ob = Get-OracleSite @{ BaseUrl = ' https://ABCD.fa.us2.oraclecloud.com:443/hcmUI/CandidateExperience/en/sites/CX_1/job/9355/?keyword=x ' }
Check 'Oracle address cut after the name' ('{0}|{1}|{2}' -f $ob.Page, $ob.Host, $ob.Name) 'https://abcd.fa.us2.oraclecloud.com/hcmUI/CandidateExperience/en/sites/CX_1|abcd.fa.us2.oraclecloud.com|CX_1'
Check 'Oracle address on an own domain' (Get-OracleSite @{ BaseUrl = 'https://careers.hospital.example.com/en/sites/jobsearch/jobs' }).Page 'https://careers.hospital.example.com/en/sites/jobsearch'
$orBad = foreach ($x in 'http://abcd.fa.us2.oraclecloud.com/hcmUI/CandidateExperience/en/sites/CX_1', 'https://abcd.fa.us2.oraclecloud.com/', '') { try { $null = Get-OracleSite @{ BaseUrl = $x }; 'accepted' } catch { 'refused' } }
Check 'Oracle bad addresses refused'   ($orBad -join ',') 'refused,refused,refused'
$op = ConvertFrom-OracleSitePage $orHtml
Check 'Oracle page: API host and number' ('{0} {1}' -f $op.Api, $op.Number) 'https://abcd.fa.us2.oraclecloud.com CX_3002'
Check 'Oracle page: other API host refused' ($null -eq (ConvertFrom-OracleSitePage ($orHtml -replace 'oraclecloud\.com', 'example.net'))) $true
Check 'Oracle page: not a career site' ($null -eq (ConvertFrom-OracleSitePage '<html></html>')) $true
Check 'Oracle place: US city'          (ConvertTo-OraclePlace 'Harborview, WM, United States') 'Harborview, WM'
Check 'Oracle place: abroad and bare country kept' ('{0}|{1}' -f (ConvertTo-OraclePlace 'Northport, Eastmark, Canada'), (ConvertTo-OraclePlace 'United States')) 'Northport, Eastmark, Canada|United States'

$ol = ConvertFrom-OracleList $orList1
Check 'Oracle list: rows with an id and a title' (($ol.Jobs | ForEach-Object Title) -join ', ') 'Systems & Network Administrator, Endpoint Engineer'
Check 'Oracle list: every place once'  $ol.Jobs[0].Location 'Harborview, WM | Brookfield, WM'
Check 'Oracle list: remote in front'   $ol.Jobs[1].Location 'Remote | Brookfield, WM'
Check 'Oracle list: total and step'    ('{0}|{1}' -f $ol.Total, $ol.Step) '5|3'
Check 'Oracle list: other reply is null' ($null -eq (ConvertFrom-OracleList ([pscustomobject]@{ items = @() }))) $true
Check 'Oracle list: none open'         (ConvertFrom-OracleList ([pscustomobject]@{ items = @([pscustomobject]@{ TotalJobsCount = 0; Limit = 100; requisitionList = $null }) })).Jobs.Count 0

$od = ConvertFrom-OracleDetail $orDetail
Check 'Oracle detail: own fields, then text' ($od.Content -like "Pay Range: *`nRemote or Onsite: Onsite`nEducation: Bachelor's*`nRun Intune & Entra ID.*Five years.*About us*") $true
Check 'Oracle detail: staff-only and short text left out' ($od.Content -notlike '*Staff only*' -and $od.Content -notlike '*Short.*') $true
Check 'Oracle detail: pay from the pay field' $od.Pay '$49.30 - $63.85 per hour'
Check 'Oracle detail: onsite is not remote' $od.Remote $false
$orDetail.items[0].requisitionFlexFields[1].Value = 'Remote'
Check 'Oracle detail: remote from the own field' (ConvertFrom-OracleDetail $orDetail).Remote $true
Check 'Oracle detail: short text when it is all there is' (ConvertFrom-OracleDetail ([pscustomobject]@{ items = @([pscustomobject]@{ ShortDescriptionStr = 'Short.' }) })).Content 'Short.'
Check 'Oracle detail: no text is null' ($null -eq (ConvertFrom-OracleDetail ([pscustomobject]@{ items = @([pscustomobject]@{ Title = 'x' }) }))) $true

# A reply with no charset: the bytes are UTF-8, while the text the web cmdlet offers
# is what Windows PowerShell 5.1 makes of them. The letter is written as a code so
# this file stays ASCII.
$orPlace = 'Caf' + [char]0xE9
function Invoke-WithRetry { param($Label, $Action) $null = $Label; & $Action }
function Invoke-WebRequest {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the web cmdlet, so the reader runs with no network.')]
    param($Uri, $UserAgent, [switch]$UseBasicParsing, $TimeoutSec, $OperationTimeoutSeconds)
    $null = $Uri, $UserAgent, $UseBasicParsing, $TimeoutSec, $OperationTimeoutSeconds
    $b = [Text.Encoding]::UTF8.GetBytes('{"Name":"' + $orPlace + '"}')
    [pscustomobject]@{ Content = [Text.Encoding]::GetEncoding(28591).GetString($b); RawContentStream = [IO.MemoryStream]::new($b) }
}
$UserAgent = 'test'; $script:WebTimeout = @{}
Check 'JSON with no charset keeps its accents' ((Invoke-Utf8Json 'https://abcd.fa.us2.oraclecloud.com/x?y').Name -ceq $orPlace) $true
# 1.23.5: the same for every other provider, which all go through Invoke-Json.
$script:ijReply = ''; $script:ijSent = ''
# Earlier sections replaced Invoke-Json with fakes and removed it, so load the real one again.
$ijFn = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Invoke-Json' }, $true))
. ([scriptblock]::Create($ijFn[0].Extent.Text))
function Invoke-WebRequest {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the web cmdlet, so the reader runs with no network.')]
    param($Uri, $Method, $UserAgent, [switch]$UseBasicParsing, $Headers, $WebSession, $Body, $ContentType)
    $null = $Uri, $UserAgent, $UseBasicParsing, $WebSession
    $script:ijSent = "$Method|$ContentType|$Body|$(if ($Headers) { $Headers.token })"
    $b = [Text.Encoding]::UTF8.GetBytes($script:ijReply)
    [pscustomobject]@{ Content = [Text.Encoding]::GetEncoding(28591).GetString($b); RawContentStream = [IO.MemoryStream]::new($b) }
}
$script:ijReply = '{"Name":"' + $orPlace + '","jobs":[{"id":1}]}'
$ij = Invoke-Json 'https://example.org/jobs?x=1'
Check 'Invoke-Json: accents kept with no charset' ($ij.Name -ceq $orPlace) $true
Check 'Invoke-Json: a plain read sends no body'   $script:ijSent 'Get|||'
$null = Invoke-Json -Uri 'https://example.org/jobs' -Method Post -Body @{ page = 1 } -Headers @{ token = 't' }
Check 'Invoke-Json: body and headers still sent'  $script:ijSent 'Post|application/json|{"page":1}|t'
$script:ijReply = '[{"id":1},{"id":2}]'
Check 'Invoke-Json: a list stays a list'          @(Invoke-Json 'https://example.org/jobs').Count 2
$script:ijReply = [string][char]0xFEFF + '{"id":7}'
Check 'Invoke-Json: a byte order mark is dropped' (Invoke-Json 'https://example.org/jobs').id 7
$script:ijReply = '<html>Sign in</html>'
Check 'Invoke-Json: a page that is not JSON comes back as text' (Invoke-Json 'https://example.org/jobs') '<html>Sign in</html>'
Remove-Item Function:\Invoke-WebRequest, Function:\Invoke-WithRetry, Function:\Invoke-Json

$script:testLog = @()
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the collector''s own Write-Log; records lines instead of printing them.')]
    param([string]$Message, [string]$Level = 'INFO')
    $script:testLog += "[$Level] $Message"
}
$script:orCalls = @(); $script:orMode = 'ok'
function Invoke-Html { param([string]$Uri)
    $script:orCalls += $Uri
    if ($script:orMode -eq 'nopage') { throw 'HTTP 503 from the fake site' }
    return $orHtml
}
function Invoke-Utf8Json { param([string]$Uri)
    $script:orCalls += $Uri
    if ($Uri -like '*Details[?]*') { if ($Uri -like '*%229355%22*') { return $orDetail } else { throw 'HTTP 404 from the fake detail' } }
    if ($script:orMode -eq 'gap') { $orBig = & $orReply @(& $orRow '1' 'Clerk' 'Harborview' $null $null) 90 100; return $orBig }
    if ($Uri -like '*offset=0,*') { return $orList1 }
    if ($script:orMode -eq 'short') { throw 'HTTP 502 from the fake list' }
    return $orList2
}
$script:Throttle = 0
$orSrc = @{ Company = 'Example Hospital'; BaseUrl = 'https://careers.hospital.example.com/en/sites/jobsearch' }
$or = @(Get-OracleJobs $orSrc)
Check 'Oracle: both pages, once each'  (($or | ForEach-Object { $_.ReqId -replace '^.*/', '' }) -join ',') '9355,W739158,9360'
Check 'Oracle: number and host from the page, never the name' (@($script:orCalls | Where-Object { $_ -like 'https://abcd.fa.us2.oraclecloud.com/hcmRestApi/*siteNumber=CX_3002,*' }).Count) 2
Check 'Oracle: next page by the step, not the rows' (($script:orCalls | Where-Object { $_ -match 'offset=(\d+)' } | ForEach-Object { [regex]::Match($_, 'offset=(\d+)').Groups[1].Value }) -join ',') '0,3'
Check 'Oracle: pod in the id, link on the site' ('{0} {1}' -f $or[0].Key, $or[0].Url) 'Oracle|abcd.fa.us2/9355 https://careers.hospital.example.com/en/sites/jobsearch/job/9355'
Check 'Oracle: applied list matches the id column' (Test-AppliedPosting $or[0] (Read-AppliedList 'Oracle|abcd.fa.us2/9355')) $true
Check 'Oracle: posted date'            $or[0].Posted '2026-12-23'
Check 'Oracle: a few unserved postings are not a warning' (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') }).Count) 0
Add-OracleDetail $or[0]
Check 'Oracle detail: pay, degree and remote filled' ('{0}|{1}|{2}' -f $or[0].Pay, $or[0].Degree, $or[0].Location) '$49.30 - $63.85 per hour|equivalency|Remote | Harborview, WM | Brookfield, WM'
Add-OracleDetail $or[2]
Check 'Oracle detail: failure is a warning, row kept' ('{0}|{1}' -f @($script:testLog | Where-Object { $_ -like '[[]WARN]*detail fetch failed for Example Hospital / Clerk*' }).Count, $or[2].Location) '1|United States'
$script:orMode = 'gap'; $script:testLog = @()
$null = Get-OracleJobs $orSrc
Check 'Oracle: a real gap is a warning' (@($script:testLog | Where-Object { $_ -like '[[]WARN]*says 90 postings but 1 were read*' }).Count) 1
$script:orMode = 'short'; $script:testLog = @()
Check 'Oracle: later page fails, rows kept' (@(Get-OracleJobs $orSrc).Count) 2
Check 'Oracle: later page failure warned once' (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') }).Count) 1
$script:orMode = 'nopage'; $script:testLog = @(); $script:orCalls = @()
$orNamed = try { $null = Get-OracleJobs $orSrc; 'read' } catch { 'refused' }
Check 'Oracle: page down, a site name is never used as the number' ('{0}|{1}' -f $orNamed, $script:orCalls.Count) 'refused|1'
$orN = @(Get-OracleJobs @{ Company = 'Example Hospital'; BaseUrl = 'https://abcd.fa.us2.oraclecloud.com/hcmUI/CandidateExperience/en/sites/CX_1' })
Check 'Oracle failover: page down, number in the address' ('{0}|{1}' -f $orN.Count, @($script:orCalls | Where-Object { $_ -like '*siteNumber=CX_1,*' }).Count) '3|2'
Check 'Oracle failover: warned'        (@($script:testLog | Where-Object { $_ -like '[[]WARN]*using the number in its address, CX_1*' }).Count) 1
Remove-Item Function:\Invoke-Html, Function:\Invoke-Utf8Json, Function:\Write-Log

# ---- EIGHTFOLD, added 1.22.0 -------------------------------------------------
# Replies follow the shape eight real career sites gave, with invented employers:
# two list addresses of which a site refuses one, ten rows a request, place names in
# each employer's own style, and two fields whose names differ only by case.
Write-Host "`n-- Eightfold: list addresses, paging, places, twin fields, failover --"
$efHtml = '<html><title>Careers at Example Coffee</title><code id="pcsx-data" style="display:none;">{&#34;domain&#34;: &#34;coffee.example.com&#34;, &#34;configs&#34;: {}}</code></html>'
$efRow = { param($id, $title, $locs, $work) [pscustomobject]@{ id = $id; name = $title; locations = @($locs); standardizedLocations = @('Elsewhere, WM, US'); postedTs = 1798088400; workLocationOption = $work; atsJobId = '7' } }
$efReply = { param($rows, $total) [pscustomobject]@{ status = 200; data = [pscustomobject]@{ positions = @($rows); count = $total } } }
$efPage1 = & $efReply @((& $efRow 481000000001 'Systems &amp; Network Administrator' @('Harborview, Westmark, United States of America', 'Harborview, Westmark, USA, 99001') 'hybrid'),
    (& $efRow 481000000002 'Endpoint Engineer' 'US-WM-Brookfield (1003)' 'remote_local'), (& $efRow $null 'No id' 'x' 'onsite')) 5
$efPage2 = & $efReply @((& $efRow 481000000002 'Endpoint Engineer' 'x' 'onsite'), (& $efRow 481000000003 'Clerk' 'United States' 'onsite')) 5
$efV2 = [pscustomobject]@{ domain = 'coffee.example.com'; count = 1; positions = @([pscustomobject]@{ id = 46000001; name = 'Network Engineer'; location = 'Harborview, WM, USA Office (HARBORVIEW)'
    locations = @('Harborview, WM, USA Office (HARBORVIEW)', 'Home - United States National (HOMEUSN)'); t_update = 1798267050; t_create = 1798088400; work_location_option = 'onsite' }) }
$efTwin = '{"data": {"jobDescription": "<p>Run <b>Intune</b>. Not a field: \"efcustomTextPayRange\": x</p>", "efcustomTextPayRange": ["19.75 to 23.40 USD"], "efcustomTextPayRateCanada": null, "efcustomTextPayrateCanada": ["CAD"], "efcustomIntDate": [1805860800], "efcustomTextWorkSite": ["Onsite"]}}'

Check 'Eightfold address: page cut off' (Get-EightfoldSite @{ BaseUrl = ' https://ExampleCoffee.eightfold.ai/careers?domain=x ' }) 'https://examplecoffee.eightfold.ai'
$efBad = foreach ($x in 'http://examplecoffee.eightfold.ai', 'https://examplecoffee', 'examplecoffee.eightfold.ai', '') { try { $null = Get-EightfoldSite @{ BaseUrl = $x }; 'accepted' } catch { 'refused' } }
Check 'Eightfold bad addresses refused' ($efBad -join ',') 'refused,refused,refused,refused'
Check 'Eightfold page: domain'         (ConvertFrom-EightfoldPage $efHtml) 'coffee.example.com'
Check 'Eightfold page: none named'     (ConvertFrom-EightfoldPage '<html></html>') ''
foreach ($c in @(
    @('2 Main St #8, Harborview, Westmark, United States', '2 Main St #8, Harborview, Westmark'), @('Harborview US-WM, United States |  N/A', 'Harborview, WM'),
    @('Harborview US-WM, United States | US-WM-Brookfield, US-WM-Harborview', 'Harborview, WM | Brookfield, WM'), @('US-WM-Harborview US-WM, United States | US-EM-Port Lake + remote', 'Harborview, WM | Port Lake + remote, EM'),
    @('US-WM-Brookfield (1003)', 'Brookfield, WM'), @('GB-Northport [27] (2003)', 'GB-Northport'), @('Vale, WM, USA Office (Federal) (VALE,WM)', 'Vale, WM'),
    @('Home - United States National (HOMEUSN)', 'Remote - United States National'), @('United States', 'United States'))) {
    Check "Eightfold place: $($c[0])" (ConvertTo-EightfoldPlace $c[0]) $c[1]
}
$el = ConvertFrom-EightfoldList $efPage1
Check 'Eightfold list: rows with an id' (($el.Jobs | ForEach-Object Title) -join ', ') 'Systems & Network Administrator, Endpoint Engineer'
Check 'Eightfold list: total, and every row in the step' ('{0}|{1}' -f $el.Total, $el.Count) '5|3'
Check 'Eightfold list: a place once'   $el.Jobs[0].Location 'Harborview, Westmark'
Check 'Eightfold list: remote in front' $el.Jobs[1].Location 'Remote | Brookfield, WM'
Check 'Eightfold list: posted date'    $el.Jobs[0].Posted '2026-12-24'
$e2 = ConvertFrom-EightfoldList $efV2
Check 'Eightfold list: the other address reads the same' ('{0}|{1}|{2}|{3}' -f $e2.Jobs[0].Id, $e2.Jobs[0].Location, $e2.Jobs[0].Posted, $e2.Total) '46000001|Harborview, WM | Remote - United States National|2026-12-24|1'
Check 'Eightfold list: refusal is null' ($null -eq (ConvertFrom-EightfoldList ([pscustomobject]@{ message = 'Not authorized' }))) $true
Check 'Eightfold list: none open'      (ConvertFrom-EightfoldList (& $efReply @() 0)).Jobs.Count 0

$twinRefused = try { $null = $efTwin | ConvertFrom-Json; 'read' } catch { 'refused' }
Check 'Eightfold twin fields: refused as sent' $twinRefused 'refused'
$ed = ConvertFrom-EightfoldDetail (Repair-EightfoldJson $efTwin | ConvertFrom-Json)
Check 'Eightfold detail: own fields, then text' ($ed.Content -like "Pay Range: 19.75 to 23.40 USD`n*CAD`nWork Site: Onsite`nRun Intune*Not a field: *efcustomTextPayRange*") $true
Check 'Eightfold detail: pay written the usual way' $ed.Pay '$19.75 - $23.40 per hour'
Check 'Eightfold detail: yearly pay'   (ConvertFrom-EightfoldDetail ([pscustomobject]@{ job_description = 'x'; efcustomTextPayRange = @('90,000 - 120,000 USD') })).Pay '$90,000 - $120,000'
$efPay = { param($field, $value) (ConvertFrom-EightfoldDetail ([pscustomobject]@{ job_description = 'x'; $field = @($value) })).Pay }
Check 'Eightfold detail: pay with no currency' ('{0}|{1}' -f (& $efPay 'efcustomTextPayRangeoffice' '91,500-148,200'), (& $efPay 'efcustomTextPayRange' '19.75 - 23.40')) '$91,500 - $148,200|$19.75 - $23.40 per hour'
Check 'Eightfold detail: a grade or Canadian pay is not pay' ('{0}|{1}' -f (& $efPay 'efcustomTextPayGrade' '5-7'), (& $efPay 'efcustomTextPayRangeCanada' '91,500-148,200')) '|'
Check 'Eightfold detail: remote from the own field' ('{0}|{1}' -f $ed.Remote, (ConvertFrom-EightfoldDetail ([pscustomobject]@{ job_description = 'x'; efcustomTextRemote = @('Remote') })).Remote) 'False|True'
Check 'Eightfold detail: no text is null' ($null -eq (ConvertFrom-EightfoldDetail ([pscustomobject]@{ data = [pscustomobject]@{ name = 'x' } }))) $true
$plainJson = '{"efcustomA": "1", "b": 2}'
Check 'Eightfold twin fields: other replies untouched' (Repair-EightfoldJson $plainJson) $plainJson
$efMap = '<urlset><url><loc>https://examplecoffee.eightfold.ai/careers?domain=coffee.example.com</loc></url><url><loc>https://examplecoffee.eightfold.ai/careers/job/481000000001-systems-administrator-caf%C3%A9--harborview-westmark-united-states?domain=coffee.example.com</loc></url></urlset>'
$em = @(ConvertFrom-EightfoldSitemap $efMap)
Check 'Eightfold site map: postings only' ('{0}|{1}|{2}' -f $em.Count, $em[0].Id, ($em[0].Title -ceq ('systems administrator caf' + [char]0xE9 + ' harborview westmark united states'))) '1|481000000001|True'

$script:testLog = @()
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the collector''s own Write-Log; records lines instead of printing them.')]
    param([string]$Message, [string]$Level = 'INFO')
    $script:testLog += "[$Level] $Message"
}
$script:efCalls = @(); $script:efMode = 'ok'
function Invoke-Html { param([string]$Uri)
    $script:efCalls += $Uri
    if ($Uri -like '*/sitemap.xml*') { if ($script:efMode -eq 'alldead') { throw 'HTTP 503 from the fake site map' } else { return $efMap } }
    if ($script:efMode -eq 'nopage') { throw 'HTTP 503 from the fake site' }
    return $efHtml
}
function Invoke-Utf8Json { param([string]$Uri)
    $script:efCalls += $Uri
    if ($Uri -like '*position_details*') { if ($Uri -like '*=481000000001&*') { return (Repair-EightfoldJson $efTwin | ConvertFrom-Json) } else { throw 'HTTP 404 from the fake detail' } }
    if ($script:efMode -in 'dead', 'alldead') { throw 'HTTP 500 from the fake list' }
    $v2 = $Uri -like '*/api/apply/v2/jobs[?]*'
    if ($script:efMode -eq 'v2') { if ($v2) { return $efV2 } else { throw 'HTTP 403 from the fake list' } }
    if ($v2) { throw 'HTTP 403 from the fake list' }
    if ($script:efMode -eq 'place' -and $Uri -like '*Eastmark*') { throw 'HTTP 502 from the fake list' }
    if ($script:efMode -eq 'stuck') { return $efPage1 }
    if ($Uri -like '*&start=0') { return $efPage1 }
    if ($script:efMode -eq 'short') { throw 'HTTP 502 from the fake list' }
    return $efPage2
}
$script:Throttle = 0
Set-Variable -Name EightfoldMax -Value 3000   # read by the reader through dynamic scope
$efWarn = { param($like) @($script:testLog | Where-Object { $_ -like "[[]WARN]*$like*" }).Count }
$efSrc = @{ Company = 'Example Coffee'; BaseUrl = 'https://examplecoffee.eightfold.ai' }
$ef = @(Get-EightfoldJobs $efSrc)
Check 'Eightfold: both pages, once each' (($ef | ForEach-Object ReqId) -join ',') 'coffee.example.com/481000000001,coffee.example.com/481000000002,coffee.example.com/481000000003'
Check 'Eightfold: next page by the rows served' (($script:efCalls | Where-Object { $_ -match 'start=(\d+)' } | ForEach-Object { [regex]::Match($_, 'start=(\d+)').Groups[1].Value }) -join ',') '0,3'
Check 'Eightfold: link on the site'    $ef[0].Url 'https://examplecoffee.eightfold.ai/careers/job/481000000001'
Check 'Eightfold: no warnings'         (& $efWarn '') 0
Check 'Eightfold: applied list matches the id column' (Test-AppliedPosting $ef[0] (Read-AppliedList 'Eightfold|coffee.example.com/481000000001')) $true
Add-EightfoldDetail $ef[0]
Check 'Eightfold detail: pay and text filled' ('{0}|{1}' -f $ef[0].Pay, ($ef[0].Content -like '*Run Intune*')) '$19.75 - $23.40 per hour|True'
Add-EightfoldDetail $ef[2]
Check 'Eightfold detail: failure is a warning, row kept' ('{0}|{1}' -f (& $efWarn 'detail fetch failed for Example Coffee / Clerk'), $ef[2].Location) '1|United States'
$script:efMode = 'v2'; $script:testLog = @(); $script:efCalls = @()
$efN = @(Get-EightfoldJobs @{ Company = 'Example Coffee'; BaseUrl = 'https://examplecoffee.eightfold.ai'; Queries = @('network', 'systems'); Locations = @('Harborview, WM') })
Check 'Eightfold: refused address asked once, then the other' ('{0}|{1}|{2}' -f $efN.Count, @($script:efCalls | Where-Object { $_ -like '*/pcsx/*' }).Count, @($script:efCalls | Where-Object { $_ -like '*/v2/*' }).Count) '1|1|2'
Check 'Eightfold: words and place sent' (@($script:efCalls | Where-Object { $_ -like '*domain=coffee.example.com*&query=systems&location=Harborview%2C%20WM&*' }).Count) 1
Check 'Eightfold: detail on the address that answered' $efN[0].DetailPath 'https://examplecoffee.eightfold.ai/api/apply/v2/jobs/46000001?domain=coffee.example.com'
Check 'Eightfold: a refused address is not a warning' (& $efWarn '') 0
$script:efMode = 'place'; $script:testLog = @()
$efP = @(Get-EightfoldJobs @{ Company = 'Example Coffee'; BaseUrl = 'https://examplecoffee.eightfold.ai'; Locations = @('Harborview, Westmark', 'Port Lake, Eastmark') })
Check 'Eightfold: one place fails, the gap is named' ('{0}|{1}' -f $efP.Count, (& $efWarn 'NOT COLLECTED this run: Port Lake, Eastmark')) '3|1'
$script:efMode = 'short'; $script:testLog = @()
Check 'Eightfold: later page fails, rows kept and warned' ('{0}|{1}' -f @(Get-EightfoldJobs $efSrc).Count, (& $efWarn 'stopped at 2 of 5')) '2|1'
$script:efMode = 'stuck'; $script:testLog = @()
Check 'Eightfold: a list that does not move on ends' ('{0}|{1}' -f @(Get-EightfoldJobs $efSrc).Count, (& $efWarn 'did not move on from row 3')) '2|1'
$script:efMode = 'ok'; $script:testLog = @(); Set-Variable -Name EightfoldMax -Value 3
Check 'Eightfold: over the limit is a warning' ('{0}|{1}' -f @(Get-EightfoldJobs $efSrc).Count, (& $efWarn 'only the newest 2 read -- add Locations')) '2|1'
Set-Variable -Name EightfoldMax -Value 3000
$script:efMode = 'nopage'; $script:testLog = @()
$efNo = try { $null = Get-EightfoldJobs $efSrc; 'read' } catch { 'refused' }
Check 'Eightfold: page down with no Domain fails loudly' $efNo 'refused'
Check 'Eightfold failover: page down, Domain in the source' ('{0}|{1}' -f @(Get-EightfoldJobs @{ Company = 'Example Coffee'; BaseUrl = 'https://examplecoffee.eightfold.ai'; Domain = 'coffee.example.com' }).Count, (& $efWarn 'using the Domain in the source')) '3|1'
$script:efMode = 'dead'; $script:testLog = @()
$efM = @(Get-EightfoldJobs $efSrc)
Check 'Eightfold failover: list down, site map read' ('{0}|{1}|{2}' -f $efM.Count, $efM[0].ReqId, (& $efWarn "using the site map's 1 addresses")) '1|coffee.example.com/481000000001|1'
Check 'Eightfold failover: no detail call for those rows' ($efM[0].PSObject.Properties.Name -contains 'DetailPath') $false
$script:efMode = 'alldead'; $script:testLog = @()
$efD = try { $null = Get-EightfoldJobs $efSrc; 'read' } catch { $_.Exception.Message }
Check 'Eightfold: everything down fails with both reasons' ($efD -like '*list failed: all postings (pcsx: HTTP 500*v2: HTTP 500*') $true
Remove-Item Function:\Invoke-Html, Function:\Invoke-Utf8Json, Function:\Write-Log

# ---- TALEO, added 1.23.0 -----------------------------------------------------
# Fictional sections: a newer one that lists postings as JSON, and an older one that
# keeps them in the page as unnamed values. The page's own script names the values.
Write-Host "`n-- Taleo: both kinds of section, paging, places, pay, failover --"
$tlCafe = 'Caf' + [char]0xE9
$tlRow = { param($id, $title, $place, $when) [pscustomobject]@{ jobId = "9$id"; contestNo = $id; linkedColumn = 0; locationsColumns = @(1); column = @($title, $place, $when) } }
$tlReply = { param($rows, $total) [pscustomobject]@{ careerSectionUnAvailable = $false; requisitionList = @($rows); pagingData = [pscustomobject]@{ currentPageNo = 1; pageSize = 25; totalCount = $total } } }
$tlPage1 = & $tlReply @((& $tlRow 'BLD0001' 'Systems &amp; Network Administrator' '["United States-Westmark-Harborview","WM-Brookfield"]' 'Dec 24, 2026'),
                        (& $tlRow 'BLD0002' 'Endpoint Engineer' '["Multiple Locations"]' '12/03/2026'), (& $tlRow '' 'No number' '["WM-Brookfield"]' 'Dec 1, 2026')) 5
$tlPage2 = & $tlReply @((& $tlRow 'BLD0002' 'Endpoint Engineer' '["Multiple Locations"]' '12/03/2026'), (& $tlRow 'BLD0003' 'Clerk' '["CA-Ontario-Port Lake"]' '')) 5
$tlNewHtml = "<html><script>var x = { portalNo: '555000111' };</script></html>"

# The older page's own encoding: values joined by !|!, each percent-encoded, with a
# backslash before a colon; then HTML-encoded into the field.
$tlEnc = { param($values) (@($values | ForEach-Object { [uri]::EscapeDataString(([string]$_ -replace ':', '\:')) }) -join '!|!') }
$tlPageOf = {
    param($names, $elements, $values, $extra, $markup)
    $history = 'ftlx0!%24!' + (& $tlEnc $values) + '!%24!x!|!y'
    "<form><input type=""hidden"" id=""initialHistory"" name=""initialHistory"" value=""$([Net.WebUtility]::HtmlEncode($history))"" />" +
    '<a href="/careersection/x?portal=555000222">Help</a><input type="hidden" name="csrftoken" value="a&amp;b" /><input type="hidden" name="ftlcompid" value="" /><input type="text" name="keyword" value="no" />' + $extra + $markup +
    "</form><script>ftl = { _hles: ['other1','other2'], _pars: [], _x: 1 }; y = { _hles: ['$($elements -join "','")'], _hlid: ['$(($names | ForEach-Object { "reqlistitem.$_" }) -join "','")'], _pars: [] };</script>"
}
$tlListNames = 'no', 'title', 'contestnumber', 'title', 'basiclocations', 'postingdate'
$tlOldHtml = & $tlPageOf $tlListNames ('A1', 'A2', 'A3', 'A4', 'A5', 'A6') ('1', "Network: $tlCafe Technician", '000101', '', 'Harborview Terminal', 'Dec 21, 2026, 7:59:00 AM', '2', 'Clerk', '000102', '', 'Westmark-Harborview', 'Dec 14, 2026') '<input type="hidden" name="listRequisition.nbElements" value="3" /><input type="hidden" name="rlPager.currentPage" value="1" />' ''
$tlAjax = 'ftlx1!$!' + (& $tlEnc ('3', 'Analyst', '000103', '', 'WM-Brookfield', 'Dec 2, 2026')) + '!$!ftlerrors!|!'
$tlJobNames = 'title', 'contestnumber', 'description', 'primarylocation', 'otherlocations', 'jobschedule', 'postingdate', 'payvalue', 'maximumsalary', 'payfrequencybasis'
$tlJobIds = 'reqT', 'reqN', 'ID1', 'ID2', 'ID3', 'ID4', 'ID5', 'ID6', 'ID7', 'ID8'
$tlSpan = { param($label, $ids) "<h2><span class=""subtitle"">$label</span></h2>" + (@($ids | ForEach-Object { "<span id=""requisitionDescriptionInterface.$_"" class=""text""></span>" }) -join '') }
$tlJobMarkup = (& $tlSpan 'Primary Location' 'ID2') + (& $tlSpan 'Other Locations' 'ID3') + (& $tlSpan 'Schedule' 'ID4') + (& $tlSpan 'Salary' ('ID6', 'ID7', 'ID8')) + (& $tlSpan 'Description' 'ID1')
$tlJobOf = { param($place, $other, $lo, $hi, $unit) & $tlPageOf $tlJobNames $tlJobIds ('Endpoint Engineer', 'BLD0002', '!*!<p>Run Intune: 100% remote support.</p>', $place, $other, 'Full-time', 'Dec 3, 2026', $lo, $hi, $unit) '' $tlJobMarkup }
$tlJobHtml = & $tlJobOf 'United States-Westmark-Harborview-12 Pier Street' 'WM-Brookfield' '71,310.25' '96,480.75' 'Yearly'
$tlMap = "<urlset><url><loc>`nhttps://examplebuilders.taleo.net/careersection/2/jobdetail.ftl?job=BLD0002&amp;lang=en`n</loc></url><url><loc>https://examplebuilders.taleo.net/careersection/2/jobdetail.ftl?lang=en&amp;job=BLD%200004</loc></url><url><loc>https://examplebuilders.taleo.net/careersection/2/jobsearch.ftl</loc></url></urlset>"

$ts = Get-TaleoSection @{ BaseUrl = ' https://ExampleBuilders.taleo.net/careersection/Ex_2/jobsearch.ftl?lang=en ' }
Check 'Taleo address: page cut off' ('{0}|{1}|{2}' -f $ts.Base, $ts.Name, $ts.Section) 'https://examplebuilders.taleo.net/careersection|examplebuilders|Ex_2'
$tlBad = foreach ($x in 'http://examplebuilders.taleo.net/careersection/2', 'https://examplebuilders.taleo.net', 'https://examplebuilders.taleo.net/careersection/jobdetail.ftl?job=1', 'https://examplebuilders.taleo.net/careersection/rest/jobboard', 'https://phe.tbe.taleo.net/careersection/2', '') { try { $null = Get-TaleoSection @{ BaseUrl = $x }; 'accepted' } catch { 'refused' } }
Check 'Taleo bad addresses refused' ($tlBad -join ',') 'refused,refused,refused,refused,refused,refused'
foreach ($c in @(@('Dec 3, 2026', '2026-12-03'), @('Dec 24, 2026, 10:00:00 PM', '2026-12-24'), @('12/03/2026, 6:00:00 AM', '2026-12-03'), @('Ongoing', ''), @('', ''))) {
    Check "Taleo date: '$($c[0])'" (ConvertTo-TaleoDate $c[0]) $c[1]
}
foreach ($c in @(@('United States-Westmark-Harborview', 'Harborview, Westmark'), @('US-Westmark-Port-Lake', 'Port-Lake, Westmark'), @('WM-Harborview', 'Harborview, WM'),
                 @('US-Westmark', 'Westmark'), @('Westmark-Harborview', 'Westmark-Harborview'), @('CA-Ontario-Port Lake', 'CA-Ontario-Port Lake'), @('Multiple Locations', ''),
                 @('Harborview Terminal, Westmark', 'Harborview Terminal, Westmark'), @('WM-Harborview, WM-Brookfield', 'Harborview, WM | Brookfield, WM'))) {
    Check "Taleo place: $($c[0])" (ConvertTo-TaleoPlace $c[0]) $c[1]
}
$tl = ConvertFrom-TaleoList $tlPage1
Check 'Taleo list: rows with a number' (($tl.Jobs | ForEach-Object Title) -join ', ') 'Systems & Network Administrator, Endpoint Engineer'
Check 'Taleo list: total, and every row in the step' ('{0}|{1}' -f $tl.Total, $tl.Count) '5|3'
Check 'Taleo list: every place'        $tl.Jobs[0].Location 'Harborview, Westmark | Brookfield, WM'
Check 'Taleo list: "Multiple Locations" is no place' $tl.Jobs[1].Location ''
Check 'Taleo list: both date styles'   ('{0}|{1}' -f $tl.Jobs[0].Posted, $tl.Jobs[1].Posted) '2026-12-24|2026-12-03'
Check 'Taleo list: other reply is null' ($null -eq (ConvertFrom-TaleoList ([pscustomobject]@{ message = 'no' }))) $true
Check 'Taleo list: none open'          (ConvertFrom-TaleoList (& $tlReply @() 0)).Jobs.Count 0

$tf = Get-TaleoField $tlOldHtml
Check 'Taleo form: hidden fields only, decoded' ('{0}|{1}' -f $tf['csrftoken'], $tf.Contains('keyword')) 'a&b|False'
$tn = Get-TaleoName $tlOldHtml
Check 'Taleo names: from the list that has them' ('{0}|{1}' -f ($tn.Field -join ','), $tn.Element[0]) 'no,title,contestnumber,title,basiclocations,postingdate|A1'
$to = @(ConvertFrom-TaleoRow @(ConvertFrom-TaleoHistory $tf['initialHistory'] $tn.Field))
Check 'Taleo older list: values named' ('{0}|{1}|{2}|{3}' -f $to.Count, $to[0].Id, $to[0].Location, $to[0].Posted) '2|000101|Harborview Terminal|2026-12-21'
Check 'Taleo older list: colon and accent kept' ($to[0].Title -ceq "Network: $tlCafe Technician") $true
Check 'Taleo older list: next page reply' (@(ConvertFrom-TaleoRow @(ConvertFrom-TaleoHistory $tlAjax $tn.Field))[0].Title) 'Analyst'
Check 'Taleo older list: number from the apply link' (@(ConvertFrom-TaleoRow @(@{ title = 'Clerk'; applyemailsubjectapplication = 'Clerk - (Job Number: 000105)' }))[0].Id) '000105'
Check 'Taleo older list: no names, no rows' (@(ConvertFrom-TaleoHistory $tf['initialHistory'] @()).Count) 0

$td = ConvertFrom-TaleoPage $tlJobHtml
Check 'Taleo posting: labels, then text' $td.Content ("Primary Location: United States-Westmark-Harborview-12 Pier Street`nOther Locations: WM-Brookfield`nSchedule: Full-time`nSalary: 71,310.25 96,480.75 Yearly`nDescription`nRun Intune: 100% remote support.")
Check 'Taleo posting: places, street number cut off' $td.Location 'Harborview, Westmark | Brookfield, WM'
Check 'Taleo posting: pay from its own fields' $td.Pay '$71,310.25 - $96,480.75 per year'
Check 'Taleo posting: hourly pay'      (ConvertFrom-TaleoPage (& $tlJobOf 'WM-Harborview' '' '31.15' '44.65' 'Hourly')).Pay '$31.15 - $44.65 per hour'
Check 'Taleo posting: Canadian pay left out' (ConvertFrom-TaleoPage (& $tlJobOf 'CA-Ontario-Port Lake' '' '71,310' '96,480' 'Yearly')).Pay ''
Check 'Taleo pay: a custom field'      (Get-TaleoPay @{ primarylocation = ''; G1000 = 'Grade 7'; G1001 = '$63,215.00/year' }) '$63,215.00 per year'
Check 'Taleo pay: zero or a grade is not pay' (Get-TaleoPay @{ payvalue = '0.00'; maximumsalary = 'Grade 7' }) ''
Check 'Taleo posting: a page with no posting is null' ($null -eq (ConvertFrom-TaleoPage '<html>The job is no longer available</html>')) $true
Check 'Taleo site map: numbers only, decoded' ((Get-TaleoSitemapId $tlMap) -join ',') 'BLD0002,BLD 0004'

function Invoke-WithRetry { param($Label, $Action) $null = $Label; & $Action }
function Invoke-WebRequest {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the web cmdlet, so the reader runs with no network.')]
    param($Uri, $UserAgent, [switch]$UseBasicParsing, $Headers, $WebSession, $Method, $Body, $ContentType, $TimeoutSec, $OperationTimeoutSeconds)
    $null = $Uri, $UserAgent, $UseBasicParsing, $Headers, $WebSession, $TimeoutSec, $OperationTimeoutSeconds
    $script:tlSent = "$Method|$ContentType"
    # The body comes back as sent, so the test covers the bytes in both directions.
    $b = if ($Body) { [byte[]]$Body } else { [Text.Encoding]::UTF8.GetBytes($tlCafe) }
    [pscustomobject]@{ Content = [Text.Encoding]::GetEncoding(28591).GetString($b); RawContentStream = [IO.MemoryStream]::new($b) }
}
Check 'Taleo fetch: accents kept'      ((Invoke-TaleoText 'https://examplebuilders.taleo.net/x') -ceq $tlCafe) $true
Check 'Taleo fetch: JSON body sent as UTF-8' ((Invoke-TaleoText 'https://examplebuilders.taleo.net/x' -Body "{$tlCafe}") -ceq "{$tlCafe}" -and $script:tlSent -eq 'Post|application/json') $true
$null = Invoke-TaleoText 'https://examplebuilders.taleo.net/x' -Body 'a=b'
Check 'Taleo fetch: a form is sent as a form' $script:tlSent 'Post|application/x-www-form-urlencoded'
Remove-Item Function:\Invoke-WebRequest, Function:\Invoke-WithRetry

$script:testLog = @()
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the collector''s own Write-Log; records lines instead of printing them.')]
    param([string]$Message, [string]$Level = 'INFO')
    $script:testLog += "[$Level] $Message"
}
$script:tlCalls = @(); $script:tlMode = 'new'
function Invoke-TaleoText { param([string]$Uri, [string]$Body, $WebSession)
    $null = $WebSession
    $script:tlCalls += "$Uri $Body"
    if ($Uri -like '*/sitemap.jss*') { if ($script:tlMode -in 'alldead', 'gapnomap') { throw 'HTTP 503 from the fake site map' } else { return $tlMap } }
    if ($Uri -like '*/jobdetail.ftl*') { if ($Uri -like '*job=BLD0002&*' -and $script:tlMode -ne 'mapdead') { return $tlJobHtml } else { return '<html>gone</html>' } }
    if ($Uri -like '*/jobsearch.ftl*') {
        if ($script:tlMode -in 'dead', 'alldead', 'mapdead') { return '<html>Career Section Unavailable</html>' }
        if ($script:tlMode -like 'old*') { return $tlOldHtml }
        return $tlNewHtml
    }
    if ($Uri -like '*/jobsearch.ajax') { if ($script:tlMode -eq 'oldshort') { throw 'HTTP 502 from the fake list' } else { return $tlAjax } }   # asked again, the last page again
    $page = [int]($Body | ConvertFrom-Json).pageNo
    if ($script:tlMode -like 'gap*') { if ($page -eq 1) { return ((& $tlReply $tlPage1.requisitionList[0] 40) | ConvertTo-Json -Depth 5) } else { return ((& $tlReply @() 40) | ConvertTo-Json -Depth 5) } }
    if ($script:tlMode -eq 'stuck') { return ($tlPage1 | ConvertTo-Json -Depth 5) }
    if ($page -eq 1) { return ($tlPage1 | ConvertTo-Json -Depth 5) }
    if ($script:tlMode -eq 'short') { throw 'HTTP 502 from the fake list' }
    return ($tlPage2 | ConvertTo-Json -Depth 5)
}
$script:Throttle = 0
Set-Variable -Name TaleoMax -Value 3000   # read by the reader through dynamic scope
$tlWarn = { param($like) @($script:testLog | Where-Object { $_ -like "[[]WARN]*$like*" }).Count }
$tlSrc = @{ Company = 'Example Builders'; BaseUrl = 'https://examplebuilders.taleo.net/careersection/2' }
$t1 = @(Get-TaleoJobs $tlSrc)
Check 'Taleo: both pages, once each'   (($t1 | ForEach-Object ReqId) -join ',') 'examplebuilders/BLD0001,examplebuilders/BLD0002,examplebuilders/BLD0003'
Check 'Taleo: the page''s portal number asked' (@($script:tlCalls | Where-Object { $_ -like '*searchjobs[?]lang=en&portal=555000111 *' }).Count) 2
Check 'Taleo: link names the section'  $t1[0].Url 'https://examplebuilders.taleo.net/careersection/2/jobdetail.ftl?job=BLD0001&lang=en'
Check 'Taleo: no warnings'             (& $tlWarn '') 0
Check 'Taleo: applied list matches the id column' (Test-AppliedPosting $t1[0] (Read-AppliedList 'Taleo|examplebuilders/BLD0001')) $true
Add-TaleoDetail $t1[1]
Check 'Taleo detail: text, pay and places filled' ('{0}|{1}|{2}' -f $t1[1].Pay, $t1[1].Location, ($t1[1].Content -like '*Run Intune*')) '$71,310.25 - $96,480.75 per year|Harborview, Westmark | Brookfield, WM|True'
Add-TaleoDetail $t1[2]
Check 'Taleo detail: an empty page is a warning, row kept' ('{0}|{1}' -f (& $tlWarn 'Example Builders / Clerk had no posting text'), $t1[2].Location) '1|CA-Ontario-Port Lake'
$script:tlCalls = @(); $script:testLog = @()
$null = Get-TaleoJobs @{ Company = 'Example Builders'; BaseUrl = $tlSrc.BaseUrl; Queries = @('network', 'systems') }
Check 'Taleo: words sent, one search each' (@($script:tlCalls | Where-Object { $_ -match '"KEYWORD":"(network|systems)"' }).Count) 4
$script:tlMode = 'short'
Check 'Taleo: later page fails, rows kept and warned' ('{0}|{1}' -f @(Get-TaleoJobs $tlSrc).Count, (& $tlWarn 'stopped at 2 of 5')) '2|1'
$script:tlMode = 'stuck'; $script:testLog = @()
Check 'Taleo: a list that does not move on ends' ('{0}|{1}' -f @(Get-TaleoJobs $tlSrc).Count, (& $tlWarn 'did not move on from page 2')) '2|1'
$script:tlMode = 'new'; $script:testLog = @(); Set-Variable -Name TaleoMax -Value 3
Check 'Taleo: over the limit is a warning' ('{0}|{1}' -f @(Get-TaleoJobs $tlSrc).Count, (& $tlWarn 'only the newest 2 read -- add Queries')) '2|1'
Set-Variable -Name TaleoMax -Value 3000
$script:tlMode = 'old'; $script:testLog = @(); $script:tlCalls = @()
$t2 = @(Get-TaleoJobs @{ Company = 'Example Builders'; BaseUrl = $tlSrc.BaseUrl; Queries = @('network') })
Check 'Taleo older section: both pages' (($t2 | ForEach-Object ReqId) -join ',') 'examplebuilders/000101,examplebuilders/000102,examplebuilders/000103'
$tlSentForm = @($script:tlCalls | Where-Object { $_ -like '*jobsearch.ajax*' })
Check 'Taleo older section: its form sent back, from page 1' ($tlSentForm.Count -eq 1 -and $tlSentForm[0] -like '*csrftoken=a%26b*rlPager.currentPage=1*' -and $tlSentForm[0] -notlike '*initialHistory*') $true
Check 'Taleo older section: 100 rows, by date' ($tlSentForm[0] -like '*listRequisition.size=100*' -and $tlSentForm[0] -like '*dropListSize=100*' -and $tlSentForm[0] -like '*dropSortBy=10*') $true
# The first live run got HTTP 500: the form's own empty ftlcompid went out beside the one added.
$tlNamesSent = @(($tlSentForm[0] -split ' ', 2)[1] -split '&' | ForEach-Object { ($_ -split '=')[0] })
Check 'Taleo older section: no field sent twice' ('{0}|{1}' -f ($tlNamesSent.Count - @($tlNamesSent | Select-Object -Unique).Count), ($tlSentForm[0] -like '*ftlcompid=rlPager*')) '0|True'
Check 'Taleo older section: Queries not used, and said so' ('{0}|{1}' -f (& $tlWarn ''), @($script:testLog | Where-Object { $_ -like '*Queries is not used*' }).Count) '0|1'
$script:tlMode = 'oldshort'; $script:testLog = @()
Check 'Taleo older section: page 2 fails, rows kept and warned' ('{0}|{1}' -f @(Get-TaleoJobs $tlSrc).Count, (& $tlWarn 'stopped at 2 of 3')) '2|1'
$script:tlMode = 'old'; $script:testLog = @(); $tlKeep = $tlOldHtml; $tlOldHtml = $tlOldHtml -replace 'nbElements" value="3"', 'nbElements" value="5"'
Check 'Taleo older section: the last page again is the end' ('{0}|{1}' -f @(Get-TaleoJobs $tlSrc).Count, (& $tlWarn '')) '3|0'
$tlOldHtml = $tlKeep
$script:tlMode = 'gap'; $script:testLog = @()
$t4 = @(Get-TaleoJobs $tlSrc)
Check 'Taleo: postings the list leaves out come from the site map' ('{0}|{1}|{2}' -f (($t4 | ForEach-Object ReqId) -join ','), (& $tlWarn ''), @($script:testLog | Where-Object { $_ -like '*site map has 2 more, and 1 of them could be read*' }).Count) 'examplebuilders/BLD0001,examplebuilders/BLD0002|0|1'
$script:testLog = @()
$null = Get-TaleoJobs @{ Company = 'Example Builders'; BaseUrl = $tlSrc.BaseUrl; Queries = @('network') }
Check 'Taleo: a short word search is a warning, not a site map read' (& $tlWarn 'says 40 postings for network but its list gave 1') 1
$script:tlMode = 'gapnomap'; $script:testLog = @()
Check 'Taleo: short list and no site map is a warning' ('{0}|{1}' -f @(Get-TaleoJobs $tlSrc).Count, (& $tlWarn 'no site map to check it against')) '1|1'
$script:tlMode = 'dead'; $script:testLog = @()
$t3 = @(Get-TaleoJobs $tlSrc)
Check 'Taleo failover: list down, postings read from the site map' ('{0}|{1}|{2}|{3}' -f $t3.Count, $t3[0].Title, $t3[0].Pay, (& $tlWarn 'section is unavailable); reading the postings in the site map')) '1|Endpoint Engineer|$71,310.25 - $96,480.75 per year|1'
Check 'Taleo failover: a posting with no text is warned, no second read' ('{0}|{1}' -f (& $tlWarn '1 posting page(s) had no text'), ($t3[0].PSObject.Properties.Name -contains 'DetailPath')) '1|False'
$script:tlMode = 'mapdead'; $tlMap = $tlMap -replace '</urlset>', '<loc>https://examplebuilders.taleo.net/careersection/2/jobdetail.ftl?job=BLD0005</loc></urlset>'
$tlD = try { $null = Get-TaleoJobs $tlSrc; 'read' } catch { $_.Exception.Message }
Check 'Taleo: postings unreadable too fails loudly' ($tlD -like "*unavailable, and the postings can't be read either") $true
$script:tlMode = 'alldead'
$tlD = try { $null = Get-TaleoJobs $tlSrc; 'read' } catch { $_.Exception.Message }
Check 'Taleo: everything down fails with the reason' $tlD 'the postings list failed: Taleo says the career section is unavailable'
Remove-Item Function:\Invoke-TaleoText, Function:\Write-Log

# ---- POSTED DATES, added 1.17.3 ----------------------------------------------
# PowerShell 7 turns ISO timestamps into DateTime while parsing JSON, and a
# DateTime in a string prints in US format with a time. ADP, Greenhouse and
# UltiPro rows showed "12/03/2026 22:14:00"; 5.1 kept the ISO text.
Write-Host "`n-- Posted: a date on both editions --"
Check 'Posted: UTC DateTime keeps its date'   (ConvertTo-PostedDate ([datetime]::new(2026, 12, 3, 22, 14, 0, [DateTimeKind]::Utc))) '2026-12-03'
Check 'Posted: unspecified DateTime'          (ConvertTo-PostedDate ([datetime]::new(2026, 12, 3, 22, 14, 0))) '2026-12-03'
Check 'Posted: DateTimeOffset as written'     (ConvertTo-PostedDate ([datetimeoffset]::new(2026, 12, 3, 22, 14, 0, [timespan]::FromHours(-8)))) '2026-12-03'
Check 'Posted: ISO text to its date'          (ConvertTo-PostedDate '2026-11-20T22:42:18Z') '2026-11-20'
Check 'Posted: a date stays a date'           (ConvertTo-PostedDate '2026-11-09') '2026-11-09'
Check 'Posted: other text passes through'     (ConvertTo-PostedDate 'Posted 3 Days Ago') 'Posted 3 Days Ago'
Check 'Posted: nothing is empty'              (ConvertTo-PostedDate $null) ''
$pdJson = '{ "postDate": "2026-12-03T22:14:00Z", "plain": "2026-12-03T22:14:00" }' | ConvertFrom-Json
Check 'Posted: Z timestamp from JSON'         (ConvertTo-PostedDate $pdJson.postDate) '2026-12-03'
Check 'Posted: no-offset timestamp from JSON' (ConvertTo-PostedDate $pdJson.plain) '2026-12-03'
Check 'New-Posting: a DateTime is never US format' (New-Posting -Source 'ADP' -Company 'X' -Title 'T' -Location '' -Url '' -ReqId '1' -Posted ([datetime]::new(2026, 12, 3, 22, 14, 0, [DateTimeKind]::Utc)) -Content '').Posted '2026-12-03'
Check 'New-Posting: text kept as it is'       (New-Posting -Source 'Workday' -Company 'X' -Title 'T' -Location '' -Url '' -ReqId '1' -Posted 'Posted Today' -Content '').Posted 'Posted Today'
# Added 1.17.5: every provider's Posted goes through ConvertTo-PostedDate. iCIMS
# wrote "2026-12-14T15:26:24-05:00", Rippling and Dayforce wrote full ISO times,
# and Lever wrote createdAt as raw epoch milliseconds.
Check 'Posted: ISO with offset keeps its date'  (ConvertTo-PostedDate '2026-12-14T15:26:24-05:00') '2026-12-14'
Check 'Posted: epoch milliseconds (Lever)'      (ConvertTo-PostedDate 1797206400000) '2026-12-14'
Check 'Posted: epoch seconds'                   (ConvertTo-PostedDate '1797206400') '2026-12-14'
Check 'Posted: a short number passes through'   (ConvertTo-PostedDate 1) '1'
Check 'New-Posting: iCIMS timestamp is a date'  (New-Posting -Source 'iCIMS' -Company 'X' -Title 'T' -Location '' -Url '' -ReqId '1' -Posted '2026-12-14T15:26:24-05:00' -Content '').Posted '2026-12-14'
Check 'New-Posting: Lever epoch is a date'      (New-Posting -Source 'Lever' -Company 'X' -Title 'T' -Location '' -Url '' -ReqId '1' -Posted 1797206400000 -Content '').Posted '2026-12-14'

# ---- iCIMS NON-US LOCATIONS, added 1.17.1 -----------------------------------
# iCIMS puts the place under a "Job Locations" label as CC-City or CC-ST-City.
# Only US-ST-City was read, so a UK-London posting kept a blank Location and
# passed the screen as "location not stated".
Write-Host "`n-- iCIMS: non-US Job Locations codes --"
$icLondon = "IC Support Specialist`n`nJob Locations`n`nUK-London`n`nPosted Date`n`n7 hours ago"
Check 'iCIMS: UK code names the country'   (Get-IcimsForeignLocation $icLondon) 'London, United Kingdom'
Check 'iCIMS: UK posting now DROPS'        (Test-LocationMatch (Get-IcimsForeignLocation $icLondon)).Ok $false
Check 'iCIMS: CRLF text read the same'     (Get-IcimsForeignLocation ($icLondon -replace "`n", "`r`n")) 'London, United Kingdom'
Check 'iCIMS: CC-ST-City form'             (Get-IcimsForeignLocation "Job Locations`nCA-ON-Toronto`nPosted Date") 'Toronto, Canada'
Check 'iCIMS: first of several places'     (Get-IcimsForeignLocation "Job Locations`n`nUK-London | DE-Berlin`n") 'London, United Kingdom'
Check 'iCIMS: unknown code kept as a place' (Get-IcimsForeignLocation "Job Locations`nZZ-Somewhere`n") 'Somewhere, ZZ'
Check 'iCIMS: US code left to the US read' (Get-IcimsForeignLocation "Job Locations`n`nUS-WM-Harborview`n") ''
Check 'iCIMS: stub code gives nothing'     (Get-IcimsForeignLocation "Job Locations`n`nUK-`n") ''
Check 'iCIMS: no label gives nothing'      (Get-IcimsForeignLocation "Our IT-Support desk`nUK-London`n") ''
$script:icPage = ''
function Invoke-Html { param([string]$Uri) $null = $Uri; return $script:icPage }
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the collector''s own Write-Log; records lines instead of printing them.')]
    param([string]$Message, [string]$Level = 'INFO')
    $script:testLog += "[$Level] $Message"
}
$script:Throttle = 0
function Get-IcimsTestPosting {
    New-Posting -Source 'iCIMS' -Company 'Example Travel' -Title 'Support Specialist' -Location '' `
        -Url 'https://careers-exampletravel.icims.com/jobs/1/support-specialist/job' -ReqId '1' -Posted '' -Content '' |
        Add-Member -NotePropertyName DetailPath -NotePropertyValue 'https://careers-exampletravel.icims.com/jobs/1/support-specialist/job?in_iframe=1' -PassThru
}
$script:icPage = '<h1>Support Specialist</h1><div>Job Locations</div><div>UK-London</div><div>Posted Date</div>'
$icP = Get-IcimsTestPosting; Add-IcimsDetail $icP
Check 'iCIMS detail: UK-London filled'     $icP.Location 'London, United Kingdom'
$script:icPage = '<div>Job Locations</div><div>UK-London | US-WM-Harborview</div>'
$icP = Get-IcimsTestPosting; Add-IcimsDetail $icP
Check 'iCIMS detail: a US place still wins' $icP.Location 'Harborview, WM'
$script:icPage = '<div>Job Locations</div><div>US-WM-Harborview</div>'
$icP = Get-IcimsTestPosting; Add-IcimsDetail $icP
Check 'iCIMS detail: US form unchanged'    $icP.Location 'Harborview, WM'
Remove-Item Function:\Invoke-Html, Function:\Write-Log, Function:\Get-IcimsTestPosting

# ---- ADP: TWO HOSTS, added 1.9.1 -------------------------------------------
# Some WorkforceNow employers live on workforcenow.cloud.adp.com and get a 404
# from workforcenow.adp.com. AdpHost picks the host; a 404 on the first page
# makes the collector try the other host once and say which one answered.
Write-Host "`n-- ADP: plain and .cloud. hosts --"
Check 'ADP host: default is the plain host'      (Get-AdpHost @{ Cid = 'x' }) 'https://workforcenow.adp.com'
Check 'ADP host: cloud host kept'                (Get-AdpHost @{ AdpHost = 'https://workforcenow.cloud.adp.com/' }) 'https://workforcenow.cloud.adp.com'
Check 'ADP host: bare host gets https'           (Get-AdpHost @{ AdpHost = 'WorkforceNow.Cloud.ADP.com' }) 'https://workforcenow.cloud.adp.com'
$adpBad = try { Get-AdpHost @{ AdpHost = 'https://example.org' }; 'accepted' } catch { 'refused' }
Check 'ADP host: other hosts refused'            $adpBad 'refused'
Check 'ADP other host: from plain'               (Get-AdpOtherHost 'https://workforcenow.adp.com') 'https://workforcenow.cloud.adp.com'
Check 'ADP other host: from cloud'               (Get-AdpOtherHost 'https://workforcenow.cloud.adp.com') 'https://workforcenow.adp.com'
Check 'ADP 404: PS 7 message'                    (Test-HttpNotFound ([Management.Automation.ErrorRecord]::new([Exception]::new('Response status code does not indicate success: 404 (Not Found).'), 'x', 'NotSpecified', $null))) $true
Check 'ADP 404: PS 5.1 message'                  (Test-HttpNotFound ([Management.Automation.ErrorRecord]::new([Exception]::new('The remote server returned an error: (404) Not Found.'), 'x', 'NotSpecified', $null))) $true
Check 'ADP 404: a 500 is not one'                (Test-HttpNotFound ([Management.Automation.ErrorRecord]::new([Exception]::new('Response status code does not indicate success: 500 (Internal Server Error).'), 'x', 'NotSpecified', $null))) $false

$adpPage = [pscustomobject]@{ jobRequisitions = @(
    [pscustomobject]@{ requisitionTitle = 'Systems Administrator'; postDate = '2026-11-02T00:00:00Z'; clientRequisitionID = 'R-101'
        customFieldGroup = [pscustomobject]@{ stringFields = @([pscustomobject]@{ stringValue = '9000000001' }) }
        requisitionLocations = @([pscustomobject]@{ address = [pscustomobject]@{ cityName = 'Harborview'; countrySubdivisionLevel1 = [pscustomobject]@{ codeValue = 'WM' } } }) }
    [pscustomobject]@{ requisitionTitle = 'Help Desk Analyst'; postDate = '2026-11-05T00:00:00Z'
        customFieldGroup = [pscustomobject]@{ stringFields = @([pscustomobject]@{ stringValue = '9000000002' }) } }
) }
$script:testLog = @()
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the collector''s own Write-Log; records lines instead of printing them.')]
    param([string]$Message, [string]$Level = 'INFO')
    $script:testLog += "[$Level] $Message"
}
$script:adpCalls = @(); $script:adpLive = 'https://workforcenow.cloud.adp.com'
function Invoke-Json { param([string]$Uri)
    $script:adpCalls += $Uri
    if (-not $Uri.StartsWith($script:adpLive + '/')) { throw 'Response status code does not indicate success: 404 (Not Found).' }
    if ($Uri -like '*$skip=0') { return $adpPage }
    return [pscustomobject]@{ jobRequisitions = @() }
}
$adpCloud = @{ Company = 'Example Clinic'; Cid = '00000000-0000-0000-0000-000000000000'; CcId = '19000101_000003' }

# set AdpHost: the cloud host answers straight away, no failover
$adpSet = @(Get-AdpJobs ($adpCloud + @{ AdpHost = 'https://workforcenow.cloud.adp.com' }))
Check 'ADP cloud: postings read'                 (($adpSet | ForEach-Object Title) -join ', ') 'Systems Administrator, Help Desk Analyst'
Check 'ADP cloud: first call on the cloud host'  ($script:adpCalls[0] -like 'https://workforcenow.cloud.adp.com/mascsr/*') $true
Check 'ADP cloud: no 404, no failover'           (@($script:testLog | Where-Object { $_ -like '*returned 404*' }).Count) 0
Check 'ADP cloud: posting url on the cloud host' $adpSet[0].Url 'https://workforcenow.cloud.adp.com/mascsr/default/mdf/recruitment/recruitment.html?cid=00000000-0000-0000-0000-000000000000&ccId=19000101_000003&lang=en_US&jobId=9000000001'
Check 'ADP cloud: detail on the cloud host'      ($adpSet[0].DetailPath -like 'https://workforcenow.cloud.adp.com/mascsr/default/careercenter/public/events/staffing/v1/job-requisitions/9000000001?cid=*') $true
Check 'ADP cloud: place and requisition'         ('{0} | {1}' -f $adpSet[0].Location, $adpSet[0].ReqId) 'Harborview, WM | R-101'
Check 'ADP cloud: posted as a date'              $adpSet[0].Posted '2026-11-02'

# no AdpHost: the plain host 404s, the cloud host answers, and the log says so
$script:adpCalls = @(); $script:testLog = @()
$adpFo = @(Get-AdpJobs $adpCloud)
Check 'ADP failover: postings still read'        $adpFo.Count 2
Check 'ADP failover: plain host tried first'     ($script:adpCalls[0] -like 'https://workforcenow.adp.com/mascsr/*') $true
Check 'ADP failover: then the cloud host'        ($script:adpCalls[1] -like 'https://workforcenow.cloud.adp.com/mascsr/*') $true
Check 'ADP failover: later pages stay on it'     (@($script:adpCalls | Select-Object -Skip 1 | Where-Object { $_ -notlike 'https://workforcenow.cloud.adp.com/*' }).Count) 0
Check 'ADP failover: url on the host that answered' ($adpFo[0].Url -like 'https://workforcenow.cloud.adp.com/*') $true
Check 'ADP failover: warns with the fix'         (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') -and $_ -like "*ADP Example Clinic: answered on https://workforcenow.cloud.adp.com -- set AdpHost='https://workforcenow.cloud.adp.com'*" }).Count) 1

# plain-host employers are unchanged: no failover, no warning
$script:adpLive = 'https://workforcenow.adp.com'; $script:adpCalls = @(); $script:testLog = @()
$adpPlain = @(Get-AdpJobs $adpCloud)
Check 'ADP plain: postings read'                 $adpPlain.Count 2
Check 'ADP plain: url on the plain host'         ($adpPlain[0].Url -like 'https://workforcenow.adp.com/mascsr/*') $true
Check 'ADP plain: no warning'                    (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') }).Count) 0

# both hosts 404: the error still reaches the caller, after one try on each
$script:adpLive = 'https://nowhere.invalid'; $script:adpCalls = @()
$adpBoth = try { $null = Get-AdpJobs $adpCloud; 'no error' } catch { $_.Exception.Message }
Check 'ADP both 404: error not swallowed'        ($adpBoth -like '*404*') $true
Check 'ADP both 404: one try per host'           $script:adpCalls.Count 2
Remove-Item Function:\Invoke-Json, Function:\Write-Log

# ---- ADP MYJOBS, added 1.13.0 ----------------------------------------------
# myjobs.adp.com/<name>/cx is ADP Recruiting Management, not WorkforceNow. The
# site's settings give a myJobsToken; the job list on my.adp.com wants it in a
# myjobstoken header and pages with $top/$skip, the total in count.
Write-Host "`n-- ADP MyJobs: myjobs.adp.com career sites --"
Check 'MyJobs name: lower-cased'                (Get-AdpMyJobsTenant @{ MyJobs = ' ExampleCareers ' }) 'examplecareers'
$mjBad = try { Get-AdpMyJobsTenant @{ MyJobs = 'example.org/x' }; 'accepted' } catch { 'refused' }
Check 'MyJobs name: a host or path refused'     $mjBad 'refused'
$mjReq = [pscustomobject]@{ reqId = '9000000000101'; jobTitle = 'Sys Admin'; publishedJobTitle = 'Systems Administrator'
    clientRequisitionID = '26-0001'; postingDate = '2026-11-20T22:42:18Z'
    jobDescription = '<p>Run the <strong>Windows</strong> estate.</p>'; jobQualifications = '<ul><li>Pay range $70,000 - $80,000 per year</li></ul>'
    requisitionLocations = @([pscustomobject]@{ address = [pscustomobject]@{ cityName = 'Harborview'; countrySubdivisionLevel1 = [pscustomobject]@{ codeValue = 'WM' } } }) }
$mjP = ConvertFrom-AdpMyJobsRequisition $mjReq 'Example Port Services' 'examplecareers'
Check 'MyJobs row: published title wins'        $mjP.Title 'Systems Administrator'
Check 'MyJobs row: place'                       $mjP.Location 'Harborview, WM'
Check 'MyJobs row: ADP reqId is the key'        $mjP.Key 'ADP|9000000000101'
Check 'MyJobs row: posting url'                 $mjP.Url 'https://myjobs.adp.com/examplecareers/cx/job-details?reqId=9000000000101'
Check 'MyJobs row: description and qualifications read' (($mjP.Content -like '*Windows estate*') -and ($mjP.Content -like '*Pay range*')) $true
Check 'MyJobs row: pay from the text'           ($mjP.Pay -like '*70,000*80,000*') $true
Check 'MyJobs row: no detail call needed'       ($mjP.PSObject.Properties.Name -contains 'DetailPath') $false
Check 'MyJobs row: posted as a date'            $mjP.Posted '2026-11-20'
$mjReq.postingDate = [datetime]::new(2026, 11, 20, 22, 42, 18, [DateTimeKind]::Utc)
Check 'MyJobs row: a DateTime posted as a date' (ConvertFrom-AdpMyJobsRequisition $mjReq 'Example Port Services' 'examplecareers').Posted '2026-11-20'
Check 'MyJobs row: no title, no posting'        ($null -eq (ConvertFrom-AdpMyJobsRequisition ([pscustomobject]@{ reqId = '1' }) 'X' 'x')) $true
$mjNoPlace = ConvertFrom-AdpMyJobsRequisition ([pscustomobject]@{ reqId = '2'; jobTitle = 'Help Desk Analyst' }) 'X' 'x'
Check 'MyJobs row: no location, still read'     ('{0}|{1}' -f $mjNoPlace.Title, $mjNoPlace.Location) 'Help Desk Analyst|'
# 1.23.4: a place with one part stopped the whole employer.
$mjAt = { param($City, $State, $Country, $CountryName) [pscustomobject]@{ address = [pscustomobject]@{ cityName = $City
    countrySubdivisionLevel1 = [pscustomobject]@{ codeValue = $State }; country = [pscustomobject]@{ codeValue = $Country; longName = $CountryName } } } }
foreach ($c in @(@('city, no state', @((& $mjAt 'Harborview' '' 'USA' 'United States')), 'Harborview'), @('state, no city', @((& $mjAt '' 'WM' 'USA' 'United States')), 'WM'),
                 @('nothing at all', @((& $mjAt '' '' 'USA' 'United States')), ''), @('abroad, no state', @((& $mjAt 'Remote' '' 'EAS' 'Eastland')), 'Remote, Eastland'),
                 @('abroad, country not region', @((& $mjAt 'Northport' 'EAS-NP' 'EAS' 'Eastland')), 'Northport, Eastland'),
                 @('several places', @((& $mjAt 'Springfield' 'IL' 'USA' 'United States'), (& $mjAt 'Harborview' 'WM' 'USA' 'United States')), 'Springfield, IL | Harborview, WM'))) {
    $mjReq.requisitionLocations = $c[1]
    Check "MyJobs place: $($c[0])"              (ConvertFrom-AdpMyJobsRequisition $mjReq 'Example' 'examplecareers').Location $c[2]
}

$script:testLog = @()
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the collector''s own Write-Log; records lines instead of printing them.')]
    param([string]$Message, [string]$Level = 'INFO')
    $script:testLog += "[$Level] $Message"
}
$script:mjCalls = @(); $script:mjHeaders = @(); $script:mjLabels = @(); $script:mjTotal = 3; $script:mjToken = 'tok-example'
function Invoke-Json { param([string]$Uri, [string]$Label, [hashtable]$Headers)
    $script:mjCalls += $Uri; $script:mjHeaders += ,$Headers; $script:mjLabels += $Label
    if ($Uri -like 'https://myjobs.adp.com/public/staffing/v1/career-site/*') { return [pscustomobject]@{ name = 'examplecareers'; myJobsToken = $script:mjToken } }
    $rows = @(1..$script:mjTotal | ForEach-Object { [pscustomobject]@{ reqId = "90000000002$_"; jobTitle = "Analyst $_" } })
    $skip = [int]([regex]::Match($Uri, '\$skip=(\d+)').Groups[1].Value)
    $top  = [int]([regex]::Match($Uri, '\$top=(\d+)').Groups[1].Value)
    return [pscustomobject]@{ count = $script:mjTotal; jobRequisitions = @($rows | Select-Object -Skip $skip -First $top) }
}
$mjSrc = @{ Company = 'Example Port Services'; MyJobs = 'examplecareers' }
$mj = @(Get-AdpJobs $mjSrc)
Check 'MyJobs: ADP source with MyJobs routes here' $mj.Count 3
Check 'MyJobs: settings read first'             ($script:mjCalls[0] -eq 'https://myjobs.adp.com/public/staffing/v1/career-site/examplecareers') $true
Check 'MyJobs: list on my.adp.com'              ($script:mjCalls[1] -like 'https://my.adp.com/myadp_prefix/mycareer/public/staffing/v1/job-requisitions/apply-custom-filters?*') $true
Check 'MyJobs: token sent in the header'        $script:mjHeaders[1].myjobstoken 'tok-example'
Check 'MyJobs: no WorkforceNow call'            (@($script:mjCalls | Where-Object { $_ -like '*workforcenow*' }).Count) 0
Check 'MyJobs: token kept out of labels and urls' (@(@($script:mjLabels) + @($script:mjCalls) | Where-Object { $_ -like '*tok-example*' }).Count) 0
Check 'MyJobs: no warning when all read'        (@($script:testLog | Where-Object { $_.StartsWith('[WARN]') }).Count) 0

# paging: 745 postings at 100 a page is eight list calls, then it stops on count.
# Reading stopped at 600 before 1.23.4.
$script:mjCalls = @(); $script:mjTotal = 745
$mj745 = @(Get-AdpMyJobs $mjSrc)
Check 'MyJobs paging: every posting read'       $mj745.Count 745
Check 'MyJobs paging: stops on count'           (@($script:mjCalls | Where-Object { $_ -like '*apply-custom-filters*' }).Count) 8
Check 'MyJobs paging: skip moves on'            (($script:mjCalls | Where-Object { $_ -like '*apply-custom-filters*' } | ForEach-Object { [regex]::Match($_, '\$skip=\d+').Value }) -join ',') '$skip=0,$skip=100,$skip=200,$skip=300,$skip=400,$skip=500,$skip=600,$skip=700'

# no token: the source fails loudly instead of reading nothing
$script:mjToken = ''
$mjNo = try { $null = Get-AdpMyJobs $mjSrc; 'no error' } catch { $_.Exception.Message }
Check 'MyJobs: no token is an error'            ($mjNo -like '*gave no myJobsToken*') $true
Remove-Item Function:\Invoke-Json, Function:\Write-Log

# ---- SOURCES CARRY THE KEYS THEIR PROVIDER READS, added 2026-11-03 -------
# The example profile shipped a Workday entry with Dc= and an iCIMS entry with
# Token=, but the collector reads WdHost and BaseUrl. Anyone copying them got a
# source that could never answer. This runs against whichever profile is loaded.
Write-Host "`n-- SOURCES: every entry has the keys its provider reads --"
$needs = @{
    Greenhouse = @('Token'); Lever = @('Token'); Workday = @('WdHost', 'Tenant', 'Site'); iCIMS = @('BaseUrl')
    UltiPro = @('Tenant', 'BoardId'); ADP = @('Cid', 'CcId'); Dayforce = @('Namespace'); Microsoft = @('Queries')
    Rippling = @('Board'); Paylocity = @('BoardId'); ApplicantPro = @('Tenant'); SmartRecruiters = @('Board'); Ashby = @('Board')
    Jobvite = @('Board'); SuccessFactors = @('BaseUrl'); Oracle = @('BaseUrl'); Eightfold = @('BaseUrl'); Taleo = @('BaseUrl')
}
$badSrc = @()
foreach ($s in @($Config.Sources)) {
    if (-not $needs.ContainsKey([string]$s.Provider)) { $badSrc += "$($s.Company): unknown Provider '$($s.Provider)'"; continue }
    $want = $needs[[string]$s.Provider]
    # An ADP MyJobs site (1.13.0) is named by MyJobs alone; it has no Cid or CcId.
    if ([string]$s.Provider -eq 'ADP' -and $s.ContainsKey('MyJobs') -and $s.MyJobs) { $want = @('MyJobs') }
    $miss = @($want | Where-Object { -not $s.ContainsKey($_) -or -not $s[$_] })
    if ($miss.Count -gt 0) { $badSrc += "$($s.Company) ($($s.Provider)): missing $($miss -join ', ')" }
    if ([string]$s.Provider -eq 'ADP') {
        try { $null = Get-AdpHost $s } catch { $badSrc += "$($s.Company) (ADP): $($_.Exception.Message)" }
        if ($s.ContainsKey('MyJobs') -and $s.MyJobs) {
            try { $null = Get-AdpMyJobsTenant $s } catch { $badSrc += "$($s.Company) (ADP): $($_.Exception.Message)" }
        }
    }
    if ([string]$s.Provider -eq 'SmartRecruiters') {
        try { $null = Get-SmartRecruitersBoard $s } catch { $badSrc += "$($s.Company) (SmartRecruiters): $($_.Exception.Message)" }
    }
    if ([string]$s.Provider -eq 'Ashby') {
        try { $null = Get-AshbyBoard $s } catch { $badSrc += "$($s.Company) (Ashby): $($_.Exception.Message)" }
    }
    if ([string]$s.Provider -eq 'Jobvite') {
        try { $null = Get-JobviteBoard $s } catch { $badSrc += "$($s.Company) (Jobvite): $($_.Exception.Message)" }
    }
    if ([string]$s.Provider -eq 'SuccessFactors') {
        try { $null = Get-SuccessFactorsBase $s } catch { $badSrc += "$($s.Company) (SuccessFactors): $($_.Exception.Message)" }
    }
    if ([string]$s.Provider -eq 'Oracle') {
        try { $null = Get-OracleSite $s } catch { $badSrc += "$($s.Company) (Oracle): $($_.Exception.Message)" }
    }
    if ([string]$s.Provider -eq 'Eightfold') {
        try { $null = Get-EightfoldSite $s } catch { $badSrc += "$($s.Company) (Eightfold): $($_.Exception.Message)" }
    }
    if ([string]$s.Provider -eq 'Taleo') {
        try { $null = Get-TaleoSection $s } catch { $badSrc += "$($s.Company) (Taleo): $($_.Exception.Message)" }
    }
}
Check 'every source has its keys'  ($badSrc -join '; ')  ''

# ---- SOURCE SCOUT (Find-JobSweepSources.ps1), added 2026-11-03 ----------
# Pure helpers only: URL reading, slug guesses, dedupe keys, entry formatting.
# The network probes are left to a live run.
Write-Host "`n-- SCOUT: careers URLs, slug guesses, dedupe, entry text --"
$scoutPath = Join-Path (Split-Path -Parent $SweepScript) 'Find-JobSweepSources.ps1'
Check 'scout script ships beside the sweep' (Test-Path -LiteralPath $scoutPath) $true
if (Test-Path -LiteralPath $scoutPath) {
    $sAst = [System.Management.Automation.Language.Parser]::ParseFile($scoutPath, [ref]$null, [ref]$parseErrors)
    Check 'scout script parses' (@($parseErrors).Count) 0
    $scoutWant = @('ConvertFrom-CareersUrl', 'Get-SlugGuess', 'Get-SourceKey', 'Format-SourceEntry', 'Get-NameFromSource', 'ConvertFrom-ScoutLine')
    $sFns = @($sAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $scoutWant -contains $n.Name }, $true))
    Check 'scout helpers all found' $sFns.Count $scoutWant.Count
    . ([scriptblock]::Create((@($sFns | ForEach-Object { $_.Extent.Text }) -join "`n`n")))

    $u = { param($x) $e = ConvertFrom-CareersUrl $x; if ($e) { Format-SourceEntry $e } else { 'none' } }
    Check 'Greenhouse board'       (& $u 'https://boards.greenhouse.io/ExampleBiotech/jobs/123')           "@{ Provider='Greenhouse'; Token='examplebiotech' }"
    Check 'Greenhouse job-boards'  (& $u 'https://job-boards.greenhouse.io/example-cloud')                 "@{ Provider='Greenhouse'; Token='example-cloud' }"
    Check 'Greenhouse embed'       (& $u 'https://boards.greenhouse.io/embed/job_board?for=examplebio')    "@{ Provider='Greenhouse'; Token='examplebio' }"
    Check 'Greenhouse API URL'     (& $u 'https://boards-api.greenhouse.io/v1/boards/examplebio/jobs')     "@{ Provider='Greenhouse'; Token='examplebio' }"
    # Added 1.17.4: an EU-hosted board is served by the same API, so it is a plain Greenhouse entry.
    Check 'Greenhouse EU job-boards' (& $u 'https://job-boards.eu.greenhouse.io/examplegroupbv/jobs/5000000101') "@{ Provider='Greenhouse'; Token='examplegroupbv' }"
    Check 'Greenhouse EU boards'   (& $u 'https://boards.eu.greenhouse.io/examplegroupbv')                 "@{ Provider='Greenhouse'; Token='examplegroupbv' }"
    Check 'Greenhouse EU embed'    (& $u 'https://job-boards.eu.greenhouse.io/embed/job_board?for=examplegroupbv') "@{ Provider='Greenhouse'; Token='examplegroupbv' }"
    Check 'Lever board'            (& $u 'https://jobs.lever.co/example-fintech/abc-123')                  "@{ Provider='Lever'; Token='example-fintech' }"
    Check 'Lever EU not offered'   (& $u 'https://jobs.eu.lever.co/example-fintech')                       'none'
    Check 'Workday tenant host'    (& $u 'https://examplehealth.wd1.myworkdayjobs.com/en-US/External/job/Westmark/Analyst_R1') "@{ Provider='Workday'; WdHost='https://examplehealth.wd1.myworkdayjobs.com'; Tenant='examplehealth'; Site='External' }"
    Check 'Workday no locale'      (& $u 'https://examplehealth.wd5.myworkdayjobs.com/Careers')            "@{ Provider='Workday'; WdHost='https://examplehealth.wd5.myworkdayjobs.com'; Tenant='examplehealth'; Site='Careers' }"
    Check 'Workday shared host'    (& $u 'https://wd3.myworkdaysite.com/en-US/recruiting/examplecity/Jobs') "@{ Provider='Workday'; WdHost='https://wd3.myworkdaysite.com'; Tenant='examplecity'; Site='Jobs' }"
    Check 'iCIMS careers host'     (& $u 'https://careers-examplebank.icims.com/jobs/1234/analyst/job')    "@{ Provider='iCIMS'; BaseUrl='https://careers-examplebank.icims.com' }"
    Check 'iCIMS www not a board'  (& $u 'https://www.icims.com/products')                                 'none'
    Check 'UltiPro default host'   (& $u 'https://recruiting.ultipro.com/exa1001examp/JobBoard/0000000A-0000-0000-0000-000000000000/') "@{ Provider='UltiPro'; Tenant='EXA1001EXAMP'; BoardId='0000000a-0000-0000-0000-000000000000' }"
    Check 'UltiPro numbered host'  (& $u 'https://recruiting2.ultipro.com/EXA1001EXAMP/JobBoard/00000000-0000-0000-0000-000000000000/?q=') "@{ Provider='UltiPro'; Tenant='EXA1001EXAMP'; UkgHost='https://recruiting2.ultipro.com'; BoardId='00000000-0000-0000-0000-000000000000' }"
    Check 'ADP cid and ccId'       (& $u 'https://workforcenow.adp.com/mascsr/default/mdf/recruitment/recruitment.html?cid=00000000-0000-0000-0000-000000000000&ccId=19000101_000001&lang=en_US') "@{ Provider='ADP'; Cid='00000000-0000-0000-0000-000000000000'; CcId='19000101_000001' }"
    Check 'ADP without cid'        (& $u 'https://workforcenow.adp.com/mascsr/default/mdf/recruitment/recruitment.html') 'none'
    Check 'ADP cloud host kept'    (& $u 'https://workforcenow.cloud.adp.com/mascsr/default/mdf/recruitment/recruitment.html?cid=00000000-0000-0000-0000-000000000000&ccId=19000101_000003&lang=en_US&jobId=1') "@{ Provider='ADP'; Cid='00000000-0000-0000-0000-000000000000'; CcId='19000101_000003'; AdpHost='https://workforcenow.cloud.adp.com' }"
    Check 'ADP MyJobs site'        (& $u 'https://myjobs.adp.com/ExampleCareers/cx/job-listing') "@{ Provider='ADP'; MyJobs='examplecareers' }"
    Check 'ADP MyJobs posting'     (& $u 'https://myjobs.adp.com/examplecareers/cx/job-details?reqId=9000000000101') "@{ Provider='ADP'; MyJobs='examplecareers' }"
    Check 'ADP MyJobs api not a site' (& $u 'https://myjobs.adp.com/public/staffing/v1/career-site/examplecareers') 'none'
    Check 'Dayforce with board'    (& $u 'https://jobs.dayforcehcm.com/en-US/examplelogistics/CANDIDATEPORTAL/jobs/123') "@{ Provider='Dayforce'; Namespace='examplelogistics'; Board='CANDIDATEPORTAL' }"
    Check 'Dayforce no board'      (& $u 'https://jobs.dayforcehcm.com/examplelogistics')                  "@{ Provider='Dayforce'; Namespace='examplelogistics'; Board='CANDIDATEPORTAL' }"
    Check 'Rippling board keeps case' (& $u 'https://ats.rippling.com/Example-Robotics/jobs/00000000-0000-0000-0000-000000000001')   "@{ Provider='Rippling'; Board='Example-Robotics' }"
    Check 'Rippling with locale'   (& $u 'https://ats.rippling.com/en-GB/example-robotics-careers/jobs')   "@{ Provider='Rippling'; Board='example-robotics-careers' }"
    Check 'Rippling API URL'       (& $u 'https://api.rippling.com/platform/api/ats/v1/board/example-robotics/jobs') "@{ Provider='Rippling'; Board='example-robotics' }"
    Check 'Rippling bare host'     (& $u 'https://ats.rippling.com/')                                     'none'
    Check 'Paylocity board'        (& $u 'https://recruiting.paylocity.com/Recruiting/Jobs/All/00000000-0000-0000-0000-0000000000AA/Example-Clinic') "@{ Provider='Paylocity'; BoardId='00000000-0000-0000-0000-0000000000aa' }"
    Check 'Paylocity other host'   (& $u 'https://2000recruiting.paylocity.com/recruiting/jobs/All/00000000-0000-0000-0000-0000000000aa') "@{ Provider='Paylocity'; PlcHost='https://2000recruiting.paylocity.com'; BoardId='00000000-0000-0000-0000-0000000000aa' }"
    Check 'Paylocity posting only' (& $u 'https://recruiting.paylocity.com/Recruiting/Jobs/Details/9000101') 'none'
    Check 'ApplicantPro tenant host' (& $u 'https://ExampleCU.applicantpro.com/jobs/9100002.html') "@{ Provider='ApplicantPro'; Tenant='examplecu' }"
    Check 'ApplicantPro jobs list'   (& $u 'https://examplecu.applicantpro.com/jobs/')            "@{ Provider='ApplicantPro'; Tenant='examplecu' }"
    Check 'ApplicantPro openings'    (& $u 'https://www.applicantpro.com/openings/examplecu/jobs/9100002') "@{ Provider='ApplicantPro'; Tenant='examplecu' }"
    Check 'ApplicantPro www is not a tenant' (& $u 'https://www.applicantpro.com/pricing')         'none'
    Check 'ApplicantPro feeds is not a tenant' (& $u 'https://feeds.applicantpro.com/site_map_index.xml') 'none'
    Check 'SmartRecruiters board page' (& $u 'https://careers.smartrecruiters.com/ExampleOutfitters1/corporate-positions') "@{ Provider='SmartRecruiters'; Board='ExampleOutfitters1' }"
    Check 'SmartRecruiters posting'    (& $u 'https://jobs.smartrecruiters.com/ExampleOutfitters1/744000000000201-systems-administrator?trid=x') "@{ Provider='SmartRecruiters'; Board='ExampleOutfitters1' }"
    Check 'Ashby board'                (& $u 'https://jobs.ashbyhq.com/ExampleOutfitters') "@{ Provider='Ashby'; Board='ExampleOutfitters' }"
    Check 'Ashby posting'              (& $u 'https://jobs.ashbyhq.com/exampleoutfitters/00000000-0000-4000-8000-000000000001/application?src=x') "@{ Provider='Ashby'; Board='exampleoutfitters' }"
    Check 'Ashby API URL'              (& $u 'https://api.ashbyhq.com/posting-api/job-board/exampleoutfitters?includeCompensation=true') "@{ Provider='Ashby'; Board='exampleoutfitters' }"
    Check 'Jobvite board'              (& $u 'https://jobs.jobvite.com/examplelaw/jobs') "@{ Provider='Jobvite'; Board='examplelaw' }"
    Check 'Jobvite posting'            (& $u 'https://jobs.jobvite.com/ExampleLaw/job/oAbC1fwV/apply?src=x') "@{ Provider='Jobvite'; Board='ExampleLaw' }"
    Check 'Jobvite older careers path' (& $u 'https://jobs.jobvite.com/careers/examplelaw/jobs') "@{ Provider='Jobvite'; Board='examplelaw' }"
    Check 'Jobvite bare careers path'  (& $u 'https://jobs.jobvite.com/careers') 'none'
    Check 'Jobvite app host is not a board' (& $u 'https://app.jobvite.com/CompanyJobs/Careers.aspx?c=x') 'none'
    Check 'SuccessFactors posting'     (& $u 'https://Jobs.energy.example.com/job/Harborview-Systems-Administrator-WM-00001/1400000101/?utm=x') "@{ Provider='SuccessFactors'; BaseUrl='https://jobs.energy.example.com' }"
    Check 'SuccessFactors search page' (& $u 'https://jobs.energy.example.com/search/?q=&sortColumn=referencedate&startrow=25') "@{ Provider='SuccessFactors'; BaseUrl='https://jobs.energy.example.com' }"
    Check 'Oracle posting'             (& $u 'https://ABCD.fa.us2.oraclecloud.com/hcmUI/CandidateExperience/en/sites/CX_1/job/9355/?utm=x') "@{ Provider='Oracle'; BaseUrl='https://abcd.fa.us2.oraclecloud.com/hcmUI/CandidateExperience/en/sites/CX_1' }"
    Check 'Oracle site on an own domain' (& $u 'https://careers.hospital.example.com/en/sites/jobsearch/jobs?keyword=x') "@{ Provider='Oracle'; BaseUrl='https://careers.hospital.example.com/en/sites/jobsearch' }"
    Check 'other /en/sites/ page is not Oracle' (& $u 'https://www.example.com/en/sites/harborview') 'none'
    Check 'Eightfold board'            (& $u 'https://ExampleCoffee.eightfold.ai/careers?query=x&domain=coffee.example.com') "@{ Provider='Eightfold'; BaseUrl='https://examplecoffee.eightfold.ai' }"
    Check 'Eightfold posting on an own address' (& $u 'https://apply.coffee.example.com/careers/job/481000000001-clerk-harborview?hl=en') "@{ Provider='Eightfold'; BaseUrl='https://apply.coffee.example.com' }"
    Check 'Eightfold search on an own address' (& $u 'https://apply.coffee.example.com/careers?start=0&domain=coffee.example.com') "@{ Provider='Eightfold'; BaseUrl='https://apply.coffee.example.com' }"
    Check 'Eightfold company site is not a board' (& $u 'https://www.eightfold.ai/careers/') 'none'
    Check 'plain careers page is not Eightfold' (& $u 'https://www.example.com/careers?team=it') 'none'
    Check 'Taleo posting'              (& $u 'https://ExampleBuilders.taleo.net/careersection/Ex_2/jobdetail.ftl?job=BLD0001&lang=en') "@{ Provider='Taleo'; BaseUrl='https://examplebuilders.taleo.net/careersection/Ex_2' }"
    Check 'Taleo posting with no section' (& $u 'https://examplebuilders.taleo.net/careersection/jobdetail.ftl?job=BLD0001') 'none'
    Check 'Taleo list service is not a section' (& $u 'https://examplebuilders.taleo.net/careersection/rest/jobboard/searchjobs') 'none'
    Check 'Taleo Business Edition is not read' (& $u 'https://phe.tbe.taleo.net/careersection/2/jobsearch.ftl') 'none'
    Check 'Microsoft keeps its own provider' (& $u 'https://apply.careers.microsoft.com/careers/job/1970393556000001') 'none'
    Check 'plain search page is not SuccessFactors' (& $u 'https://www.example.com/search/?q=jobs') 'none'
    Check 'SuccessFactors posting under a brand' (& $u 'https://jobs.energy.example.com/ExampleGas/job/Harborview-Analyst-WM/1400000101/') "@{ Provider='SuccessFactors'; BaseUrl='https://jobs.energy.example.com' }"
    Check 'SuccessFactors posting, newer number' (& $u 'https://jobs.energy.example.com/job/Systems-Administrator/174697-en_GB/') "@{ Provider='SuccessFactors'; BaseUrl='https://jobs.energy.example.com' }"
    Check 'short job number is not SuccessFactors'  (& $u 'https://www.example.com/job/systems-administrator/1234') 'none'
    Check 'Ashby api path not a board' (& $u 'https://jobs.ashbyhq.com/api/non-user-graphql') 'none'
    Check 'SmartRecruiters app path is not a board' (& $u 'https://jobs.smartrecruiters.com/oneclick-ui/company/x/job/1') 'none'
    Check 'unknown site'           (& $u 'https://www.example.com/careers')                                'none'
    Check 'blank URL'              (& $u '')                                                               'none'

    Check 'slug: suffix dropped'   ((Get-SlugGuess 'Example Logistics, Inc.') -join ',')  'examplelogistics,example-logistics'
    Check 'slug: one word'         ((Get-SlugGuess 'Examplecorp') -join ',')              'examplecorp'
    Check 'slug: ampersand'        ((Get-SlugGuess 'Smith & Example LLC') -join ',')      'smithandexample,smith-and-example'
    Check 'slug: leading The'      ((Get-SlugGuess 'The Example Company') -join ',')      'example'
    Check 'slug: blank'            (@(Get-SlugGuess '').Count)                            0

    Check 'key: Workday ignores case'  (Get-SourceKey @{ Provider='Workday'; Tenant='ExampleHealth'; Site='External' }) 'workday|examplehealth|external'
    Check 'key: Dayforce board default' (Get-SourceKey @{ Provider='Dayforce'; Namespace='examplelogistics' }) 'dayforce|examplelogistics|candidateportal'
    Check 'key: iCIMS trailing slash'  (Get-SourceKey @{ Provider='iCIMS'; BaseUrl='https://careers-examplebank.icims.com/' }) 'icims|https://careers-examplebank.icims.com'
    Check 'entry quotes apostrophes'   (Format-SourceEntry @{ Provider='Lever'; Company="Example's Bakery"; Token='examples' }) "@{ Provider='Lever'; Company='Example''s Bakery'; Token='examples' }"
    Check 'key: Rippling board'        (Get-SourceKey @{ Provider='Rippling'; Board='Example-Robotics' }) 'rippling|example-robotics'
    Check 'key: Paylocity board'       (Get-SourceKey @{ Provider='Paylocity'; BoardId='00000000-0000-0000-0000-0000000000AA' }) 'paylocity|00000000-0000-0000-0000-0000000000aa'
    Check 'name from Paylocity slug'   (Get-NameFromSource (ConvertFrom-CareersUrl 'https://recruiting.paylocity.com/recruiting/jobs/All/00000000-0000-0000-0000-0000000000aa/Example-Clinic-LLC')) 'Example Clinic LLC'
    Check 'key: ApplicantPro tenant'   (Get-SourceKey @{ Provider='ApplicantPro'; Tenant='ExampleCU' }) 'applicantpro|examplecu'
    Check 'key: SmartRecruiters board' (Get-SourceKey @{ Provider='SmartRecruiters'; Board='ExampleOutfitters1' }) 'smartrecruiters|exampleoutfitters1'
    Check 'key: Ashby board'           (Get-SourceKey @{ Provider='Ashby'; Board='ExampleOutfitters' }) 'ashby|exampleoutfitters'
    Check 'key: Jobvite board'         (Get-SourceKey @{ Provider='Jobvite'; Board='ExampleLaw' }) 'jobvite|examplelaw'
    Check 'key: Oracle site'           (Get-SourceKey @{ Provider='Oracle'; BaseUrl='https://careers.hospital.example.com/en/sites/JobSearch/' }) 'oracle|https://careers.hospital.example.com/en/sites/jobsearch'
    Check 'key: Eightfold site'        (Get-SourceKey @{ Provider='Eightfold'; BaseUrl='https://ExampleCoffee.eightfold.ai/' }) 'eightfold|https://examplecoffee.eightfold.ai'
    Check 'key: Taleo section'         (Get-SourceKey @{ Provider='Taleo'; BaseUrl='https://ExampleBuilders.taleo.net/careersection/2/' }) 'taleo|https://examplebuilders.taleo.net/careersection/2'
    Check 'key: SuccessFactors site'   (Get-SourceKey @{ Provider='SuccessFactors'; BaseUrl='https://Jobs.energy.example.com/' }) 'successfactors|https://jobs.energy.example.com'
    Check 'key: ADP MyJobs site'       (Get-SourceKey @{ Provider='ADP'; MyJobs='ExampleCareers' }) 'adp|myjobs|examplecareers'
    Check 'key: ADP WorkforceNow cid'  (Get-SourceKey @{ Provider='ADP'; Cid='00000000-0000-0000-0000-00000000000A'; CcId='19000101_000001' }) 'adp|00000000-0000-0000-0000-00000000000a'
    Check 'name from Rippling board'   (Get-NameFromSource @{ Provider='Rippling'; Board='example-robotics' }) 'example-robotics'
    Check 'name from ADP MyJobs site'  (Get-NameFromSource @{ Provider='ADP'; MyJobs='examplecareers' }) 'examplecareers'
    Check 'name from iCIMS host'       (Get-NameFromSource @{ Provider='iCIMS'; BaseUrl='https://careers-examplebank.icims.com' }) 'examplebank'

    $l = { param($x) $e = ConvertFrom-ScoutLine $x; if ($e) { '{0}|{1}' -f $e.Company, $e.Url } else { 'none' } }
    Check 'line: name and URL'     (& $l 'Example Health, https://examplehealth.wd1.myworkdayjobs.com/External') 'Example Health|https://examplehealth.wd1.myworkdayjobs.com/External'
    Check 'line: URL only'         (& $l '  https://jobs.lever.co/example-fintech ')  '|https://jobs.lever.co/example-fintech'
    Check 'line: name only'        (& $l 'Example Logistics')                         'Example Logistics|'
    Check 'line: comment skipped'  (& $l '# not this one')                            'none'
    Check 'line: blank skipped'    (& $l '   ')                                       'none'
}

# ---- EMPLOYER DISCOVERY (Find-JobSweepEmployers.ps1), added 1.10.0 ---------
# Readers for the public datasets, the zone, the already-in-profile check, the
# merge and robots.txt. All offline: fixtures stand in for the downloads.
Write-Host "`n-- DISCOVERY: dataset readers, zone, profile match, robots --"
$discPath = Join-Path (Split-Path -Parent $SweepScript) 'Find-JobSweepEmployers.ps1'
Check 'discovery script ships beside the sweep' (Test-Path -LiteralPath $discPath) $true
if (Test-Path -LiteralPath $discPath) {
    $dAst = [System.Management.Automation.Language.Parser]::ParseFile($discPath, [ref]$null, [ref]$parseErrors)
    Check 'discovery script parses' (@($parseErrors).Count) 0
    $discWant = @('Get-DiscoverySetting', 'ConvertTo-ZipFive', 'ConvertTo-NameCase', 'Test-EmployerInZone', 'Get-EmployerNameKey',
                  'Test-EmployerInProfile', 'Get-NteeIndustry', 'Assert-DatasetColumn', 'New-EmployerRow', 'ConvertFrom-IrsEoCsv',
                  'ConvertFrom-NcuaCallReport', 'Get-NcuaNewestZip', 'ConvertFrom-FdicInstitution', 'ConvertFrom-LocalEmployerCsv',
                  'Merge-EmployerRow', 'Test-RobotsAllowed', 'Get-EmployerNameExclusion',
                  'Get-EmployerIndustryExclusion', 'Resolve-EmployerInZone')
    $dFns = @($dAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $discWant -contains $n.Name }, $true))
    Check 'discovery helpers all found' $dFns.Count $discWant.Count
    . ([scriptblock]::Create((@($dFns | ForEach-Object { $_.Extent.Text }) -join "`n`n")))

    $dSet = Get-DiscoverySetting @{ Discovery = @{ State = 'wm'; ZoneZipPrefixes = @('000'); ZoneZips = @('00150'); ZoneCities = @('Harborview')
                                                   ZoneExcludeZips = @('00077'); ZoneExcludeCities = @('Eastgate'); NteeExclude = @('X') } }
    Check 'setting: state upper-cased'       $dSet.State 'WM'
    Check 'setting: default revenue floor'   $dSet.MinNonprofitRevenue 10000000
    Check 'setting: default datasets'        ($dSet.Datasets -join ',') 'IRS,NCUA,FDIC,Local'
    Check 'setting: no Discovery block'      ((Get-DiscoverySetting @{}).MinBankAssets) 500000000

    $nxSet = Get-DiscoverySetting @{ Discovery = @{ NameExclude = @('^(the )?harborview community fund$', 'hospital foundation$', '') } }
    Check 'setting: NameExclude default empty' (@((Get-DiscoverySetting @{}).NameExclude).Count) 0
    Check 'setting: NameExclude blank dropped' (@($nxSet.NameExclude).Count) 2
    Check 'name exclude: anchored, any case'  (Get-EmployerNameExclusion 'THE HARBORVIEW COMMUNITY FUND' $nxSet) '^(the )?harborview community fund$'
    Check 'name exclude: anchored, not longer' (Get-EmployerNameExclusion 'Harborview Community Fund Housing' $nxSet) ''
    Check 'name exclude: suffix pattern'      (Get-EmployerNameExclusion 'Example Hospital Foundation' $nxSet) 'hospital foundation$'
    Check 'name exclude: parent kept'         (Get-EmployerNameExclusion 'Example Hospital' $nxSet) ''
    Check 'name exclude: none set'            (Get-EmployerNameExclusion 'Example Hospital Foundation' $dSet) ''
    # IndustryExclude, added 2026-11-20 (1.12.0): kinds of employer to drop from any dataset.
    $ixSet = Get-DiscoverySetting @{ Discovery = @{ IndustryExclude = @('consult', '\bmsp\b|managed (it )?services', 'aerospace', '') } }
    Check 'setting: IndustryExclude default empty' (@((Get-DiscoverySetting @{}).IndustryExclude).Count) 0
    Check 'setting: IndustryExclude blank dropped' (@($ixSet.IndustryExclude).Count) 3
    Check 'industry exclude: consultancy'     (Get-EmployerIndustryExclusion 'IT Consulting' $ixSet) 'consult'
    Check 'industry exclude: MSP'             (Get-EmployerIndustryExclusion 'MSP' $ixSet) '\bmsp\b|managed (it )?services'
    Check 'industry exclude: managed services' (Get-EmployerIndustryExclusion 'Managed IT Services' $ixSet) '\bmsp\b|managed (it )?services'
    Check 'industry exclude: aerospace'       (Get-EmployerIndustryExclusion 'Aerospace and Defense' $ixSet) 'aerospace'
    Check 'industry exclude: data centre kept' (Get-EmployerIndustryExclusion 'data centre' $ixSet) ''
    Check 'industry exclude: blank kept'      (Get-EmployerIndustryExclusion '' $ixSet) ''
    Check 'industry exclude: none set'        (Get-EmployerIndustryExclusion 'IT Consulting' $dSet) ''
    $exNx = @()
    try {
        $exProf = Import-PowerShellDataFile -LiteralPath (Join-Path (Split-Path -Parent $SweepScript) 'JobSweep.local.example.psd1')
        $exNx = @((Get-DiscoverySetting $exProf).NameExclude)
    } catch { Write-Verbose "example profile not read: $($_.Exception.Message)" }
    Check 'example: NameExclude shipped'      ($exNx.Count -gt 0) $true
    $badNx = @($exNx | Where-Object { try { $null = [regex]::new([string]$_); $false } catch { $true } })
    Check 'example: NameExclude patterns compile' $badNx.Count 0

    Check 'zone: ZIP prefix'                 (Test-EmployerInZone '00012-3456' 'Lakeside' $dSet) $true
    Check 'zone: exact ZIP'                  (Test-EmployerInZone '00150' 'Northfield' $dSet) $true
    Check 'zone: city, any case'             (Test-EmployerInZone '' 'HARBORVIEW' $dSet) $true
    Check 'zone: excluded ZIP wins'          (Test-EmployerInZone '00077' 'Harborview' $dSet) $false
    Check 'zone: excluded city wins'         (Test-EmployerInZone '00012' 'Eastgate' $dSet) $false
    Check 'zone: outside'                    (Test-EmployerInZone '00199' 'Elsewhere' $dSet) $false
    Check 'zone: none set = all in'          (Test-EmployerInZone '00199' 'Elsewhere' (Get-DiscoverySetting @{})) $true
    Check 'ZIP+4 to five digits'             (ConvertTo-ZipFive '00012-3456') '00012'
    Check 'name case from capitals'          (ConvertTo-NameCase 'EXAMPLE  HEALTH SERVICES INC') 'Example Health Services Inc'
    Check 'name case left when mixed'        (ConvertTo-NameCase 'ExampleCU of Westmark') 'ExampleCU of Westmark'

    Check 'name key: suffix and The'         (Get-EmployerNameKey 'The Example Clinic, Inc.') 'example clinic'
    Check 'name key: ampersand'              (Get-EmployerNameKey 'Smith & Example LLC') 'smith and example'
    $pk = @{ (Get-EmployerNameKey 'Example Health') = 'Example Health'; (Get-EmployerNameKey 'Harborview Credit Union') = 'Harborview Credit Union' }
    Check 'profile: same name'               (Test-EmployerInProfile 'EXAMPLE HEALTH' $pk) 'Example Health'
    Check 'profile: longer dataset name'     (Test-EmployerInProfile 'Example Health Services' $pk) 'Example Health'
    Check 'profile: shorter dataset name'    (Test-EmployerInProfile 'Harborview' $pk) 'Harborview Credit Union'
    Check 'profile: no partial word'         (Test-EmployerInProfile 'Example Healthcare Partners' $pk) ''

    Check 'NTEE: health care'                (Get-NteeIndustry 'E220') 'health care'
    Check 'NTEE: H is a research institute'  (Get-NteeIndustry 'H120') 'research institute (medical)'
    Check 'NTEE: U is a research institute'  (Get-NteeIndustry 'U20') 'research institute (science and technology)'
    Check 'NTEE: blank'                      (Get-NteeIndustry '') 'nonprofit (unclassified)'

    $irs = @'
"EIN","NAME","ICO","CITY","STATE","ZIP","REVENUE_AMT","NTEE_CD"
"000000001","EXAMPLE MEDICAL CENTER","","HARBORVIEW","WM","00012-0001","250000000","E220"
"000000002","EXAMPLE CHAPEL","","HARBORVIEW","WM","00012-0002","40000000","X20"
"000000003","SMALL EXAMPLE FUND","","HARBORVIEW","WM","00012-0003","900000","T20"
"000000004","EXAMPLE TRAINING ALLIANCE","","ELSEWHERE","WM","00199-0004","15000000",""
'@
    $ir = @(ConvertFrom-IrsEoCsv $irs $dSet)
    Check 'IRS: floor and NTEE exclusion'    (($ir | ForEach-Object company) -join ', ') 'Example Medical Center, Example Training Alliance'
    Check 'IRS: revenue as size'             ('{0} {1}' -f $ir[0].size_measure, $ir[0].size_value) 'revenue 250000000'
    Check 'IRS: industry and note'           ('{0} | {1}' -f $ir[0].industry, $ir[0].notes) 'health care | NTEE E220'
    Check 'IRS: EIN and five-digit ZIP'      ('{0} {1}' -f $ir[0].source_id, $ir[0].zip) '000000001 00012'
    $irsSub = @'
"EIN","NAME","CITY","ZIP","SUBSECTION","REVENUE_AMT","NTEE_CD"
"000000005","EXAMPLE HOSPITAL","HARBORVIEW","00012","03","50000000","E22"
"000000006","EXAMPLE WELFARE TRUST","HARBORVIEW","00012","09","90000000",""
"000000007","EXAMPLE CREDIT UNION","HARBORVIEW","00012","14","60000000",""
'@
    $irsSubSet = Get-DiscoverySetting @{ Discovery = @{ State = 'WM'; IrsSubsections = @('3', '14') } }
    Check 'IRS: subsections kept, trust dropped' ((@(ConvertFrom-IrsEoCsv $irsSub $irsSubSet) | ForEach-Object company) -join ', ') 'Example Hospital, Example Credit Union'
    Check 'IRS: no subsection list keeps all'  (@(ConvertFrom-IrsEoCsv $irsSub $dSet).Count) 3
    $irsDrift = try { $null = ConvertFrom-IrsEoCsv ("`"EIN`",`"NAME`",`"CITY`",`"ZIP`"`n`"1`",`"A`",`"B`",`"00012`"") $dSet; 'read' } catch { $_.Exception.Message }
    Check 'IRS: column drift is loud'        $irsDrift 'IRS EO BMF : missing column(s) REVENUE_AMT, NTEE_CD'

    $foicu = @'
"CU_NUMBER","CYCLE_DATE","CU_NAME","CITY","STATE","ZIP_CODE"
101,6/30/2026 0:00:00,"HARBORVIEW EXAMPLE","Harborview","WM","00012"
102,6/30/2026 0:00:00,"TINY EXAMPLE","Harborview","WM","00012"
103,6/30/2026 0:00:00,"OTHER STATE EXAMPLE","Elsewhere","ZZ","00199"
'@
    $fs220 = @'
"CU_NUMBER","CYCLE_DATE","ACCT_007","ACCT_010"
101,6/30/2026 0:00:00,1,2500000000
102,6/30/2026 0:00:00,1,5000000
103,6/30/2026 0:00:00,1,9000000000
'@
    $cu = @(ConvertFrom-NcuaCallReport $foicu $fs220 $dSet)
    Check 'NCUA: state and asset floor'      (($cu | ForEach-Object company) -join ', ') 'Harborview Example Credit Union'
    Check 'NCUA: ACCT_010 as assets'         ('{0} {1} {2}' -f $cu[0].size_measure, $cu[0].size_value, $cu[0].industry) 'assets 2500000000 credit union'
    $cuKeep = @(ConvertFrom-NcuaCallReport ($foicu -replace '"HARBORVIEW EXAMPLE"', '"HARBORVIEW EXAMPLE CU"') $fs220 $dSet)
    Check 'NCUA: CU in the name kept as is'  $cuKeep[0].company 'Harborview Example Cu'
    $ncuaDrift = try { $null = ConvertFrom-NcuaCallReport $foicu "`"CU_NUMBER`",`"ACCT_999`"`n101,1" $dSet; 'read' } catch { $_.Exception.Message }
    Check 'NCUA: column drift is loud'       $ncuaDrift 'NCUA FS220 : missing column(s) ACCT_010'
    $ncuaPage = '<a href="/files/publications/analysis/call-report-data-2025-12.zip">Q4</a> <a href="/files/publications/analysis/call-report-data-2026-06.zip">Q2</a> <a href="/files/publications/analysis/call-report-data-2026-03.zip">Q1</a>'
    Check 'NCUA: newest zip by quarter'      (Get-NcuaNewestZip $ncuaPage) 'https://ncua.gov/files/publications/analysis/call-report-data-2026-06.zip'
    Check 'NCUA: no zip link'                (Get-NcuaNewestZip '<p>none</p>') ''

    $fdic = '{"meta":{"total":2},"data":[{"data":{"NAME":"Example Savings Bank","CITY":"Harborview","ZIP":"00012","ASSET":2500000,"WEBADDR":"www.examplesavings.example","CERT":"9001"}},{"data":{"NAME":"Tiny Example Bank","CITY":"Harborview","ZIP":"00012","ASSET":90000,"WEBADDR":"","CERT":"9002"}}]}'
    $bk = @(ConvertFrom-FdicInstitution $fdic $dSet)
    Check 'FDIC: asset floor'                $bk.Count 1
    Check 'FDIC: thousands to dollars'       $bk[0].size_value 2500000000
    Check 'FDIC: website gets https'         $bk[0].website 'https://www.examplesavings.example'

    $loc = @(ConvertFrom-LocalEmployerCsv "company,website,city,zip`nHarborview Port Authority,,Harborview,00012`n,,,`n" 'gov.csv')
    Check 'local CSV: blank company skipped' $loc.Count 1
    Check 'local CSV: dataset names file'    $loc[0].source_dataset 'local: gov.csv'
    $man = @(ConvertFrom-LocalEmployerCsv "company,industry,source_dataset`nExample Data Centre,data centre,manual`nExample Studio,gaming studio,`n" 'employers-manual.csv')
    Check 'local CSV: source_dataset kept'   $man[0].source_dataset 'manual'
    Check 'local CSV: blank source_dataset'  $man[1].source_dataset 'local: employers-manual.csv'
    # in_zone in your own CSV, added 2026-11-20 (1.12.0): it wins over ZIP and city.
    $izr = @(ConvertFrom-LocalEmployerCsv "company,city,zip,in_zone`nExample Port District,,,true`nExample Water District,Harborview,00012,no`nExample Library,Harborview,00012,`nExample Transit,Eastgate,,TRUE`n" 'gov.csv')
    Check 'in_zone: true with no address'    (Resolve-EmployerInZone $izr[0] $dSet) $true
    Check 'in_zone: no beats an in-zone ZIP' (Resolve-EmployerInZone $izr[1] $dSet) $false
    Check 'in_zone: blank falls to ZIP'      (Resolve-EmployerInZone $izr[2] $dSet) $true
    Check 'in_zone: TRUE beats excluded city' (Resolve-EmployerInZone $izr[3] $dSet) $true
    Check 'in_zone: dataset row uses ZIP'    (Resolve-EmployerInZone (New-EmployerRow -Company 'X' -Website '' -Industry '' -Dataset 'IRS EO BMF' -SourceId '' -City 'Eastgate' -Zip '00012' -SizeMeasure '' -SizeValue '' -Notes '') $dSet) $false
    $izm = @(Merge-EmployerRow @(
        (New-EmployerRow -Company 'Example Port District' -Website '' -Industry 'government' -Dataset 'IRS EO BMF' -SourceId '9' -City '' -Zip '' -SizeMeasure 'revenue' -SizeValue 5 -Notes ''),
        $izr[0]))
    Check 'in_zone: kept through a merge'    (Resolve-EmployerInZone $izm[0] $dSet) $true
    $locDrift = try { $null = ConvertFrom-LocalEmployerCsv "name,city`nA,B" 'x.csv'; 'read' } catch { $_.Exception.Message }
    Check 'local CSV: needs company'         $locDrift 'local CSV x.csv : missing column(s) company'

    $m = @(Merge-EmployerRow @(
        (New-EmployerRow -Company 'Example Medical Center' -Website '' -Industry 'health care' -Dataset 'IRS EO BMF' -SourceId '1' -City 'Harborview' -Zip '00012' -SizeMeasure 'revenue' -SizeValue 250000000 -Notes 'NTEE E220'),
        (New-EmployerRow -Company 'EXAMPLE MEDICAL CENTER INC' -Website 'https://emc.example' -Industry 'health care' -Dataset 'local: x.csv' -SourceId '' -City 'Harborview' -Zip '00012' -SizeMeasure '' -SizeValue '' -Notes ''),
        (New-EmployerRow -Company 'Example Savings Bank' -Website '' -Industry 'bank' -Dataset 'FDIC' -SourceId '9001' -City 'Harborview' -Zip '00012' -SizeMeasure 'assets' -SizeValue 2500000000 -Notes '')))
    Check 'merge: one row per employer'      $m.Count 2
    Check 'merge: larger row kept'           $m[0].source_dataset 'IRS EO BMF'
    Check 'merge: website carried over'      $m[0].website 'https://emc.example'
    Check 'merge: note names the other'      $m[0].notes 'NTEE E220; also in local: x.csv'

    $rbAll = "User-agent: Examplebot`nUser-agent: Otherbot`nAllow: /`n`nUser-agent: *`nDisallow: /"
    Check 'robots: named bots only, * blocked' (Test-RobotsAllowed $rbAll '/careers/example') $false
    Check 'robots: bare CR line endings'     (Test-RobotsAllowed "User-agent: Examplebot`rAllow: /`r`rUser-agent: *`rDisallow: /" '/') $false
    $rbMix = "User-agent: *`r`nAllow: /core/*.css`$`r`nDisallow: /core/`r`nDisallow: /search/`r`nDisallow: /*search=*"
    Check 'robots: path not listed'          (Test-RobotsAllowed $rbMix '/pub/data/eo_wm.csv') $true
    Check 'robots: disallowed prefix'        (Test-RobotsAllowed $rbMix '/search/thing') $false
    Check 'robots: longer Allow wins'        (Test-RobotsAllowed $rbMix '/core/site.css') $true
    Check 'robots: $ anchors the end'        (Test-RobotsAllowed $rbMix '/core/site.css?v=2') $false
    Check 'robots: * inside a pattern'       (Test-RobotsAllowed $rbMix '/list?x=1&search=a') $false
    Check 'robots: empty Disallow allows'    (Test-RobotsAllowed "User-agent: *`nDisallow:" '/anything') $true
    Check 'robots: no file allows'           (Test-RobotsAllowed '' '/anything') $true
}

# ---- CAREERS-PAGE FINDER (Find-JobSweepSources.ps1 -EmployerCsv), added 1.11.0 -
# Link reading, the careers-link pick, ATS detection, domain guesses and the
# namesake check. Offline: fixture pages stand in for employer sites.
Write-Host "`n-- FINDER: careers links, ATS detection, website guesses --"
if ((Test-Path -LiteralPath $scoutPath) -and (Get-Command Get-EmployerNameKey -ErrorAction SilentlyContinue)) {
    $finderWant = @('Get-UnsupportedAtsHost', 'Get-PageLink', 'Select-CareersLink', 'Find-AtsReference', 'Get-EmployerWord',
                    'Get-DomainGuess', 'Test-PageNamesEmployer', 'Test-PageNeedsBrowser')
    $fFns = @($sAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $finderWant -contains $n.Name }, $true))
    Check 'finder helpers all found' $fFns.Count $finderWant.Count
    . ([scriptblock]::Create((@($fFns | ForEach-Object { $_.Extent.Text }) -join "`n`n")))

    Check 'legacy Dayforce URL'      (& $u 'https://usr58.dayforcehcm.com/CandidatePortal/en-US/examplelogistics/Posting/View/123') "@{ Provider='Dayforce'; Namespace='examplelogistics'; Board='CANDIDATEPORTAL' }"
    Check 'legacy Dayforce us host'  (& $u 'https://us62.dayforcehcm.com/CandidatePortal/examplelogistics') "@{ Provider='Dayforce'; Namespace='examplelogistics'; Board='CANDIDATEPORTAL' }"

    $home1 = @'
<html><head><title>Harborview Example Clinic | Care close to home</title></head><body>
<a href="/about">About</a> <a href="/volunteer-opportunities/">Volunteer opportunities</a>
<a href="/careers/">Careers</a> <a href="https://www.example.org/donate">Donate</a>
<a href="mailto:hr@example.org">Email</a> <a href="#top">Top</a>
<footer>100 Example Way, Harborview, WM 00012</footer></body></html>
'@
    $lk = @(Get-PageLink $home1 'https://www.harborviewexampleclinic.org/')
    Check 'links: mailto and anchors dropped'  $lk.Count 4
    Check 'links: made absolute'               $lk[2].Url 'https://www.harborviewexampleclinic.org/careers/'
    Check 'careers: "Careers" beats volunteer' (Select-CareersLink $lk) 'https://www.harborviewexampleclinic.org/careers/'
    $volOnly = @([pscustomobject]@{ Url = 'https://x.example.org/volunteer-opportunities/'; Text = 'Volunteer opportunities' })
    Check 'careers: volunteer page refused'    (Select-CareersLink $volOnly) ''
    $pathOnly = @([pscustomobject]@{ Url = 'https://x.example.org/about/join-us/'; Text = 'Get involved' })
    Check 'careers: path alone counts'         (Select-CareersLink $pathOnly) 'https://x.example.org/about/join-us/'
    $res = @([pscustomobject]@{ Url = 'https://x.example.org/learn/career-resources'; Text = 'Career resources' })
    Check 'careers: career resources refused'  (Select-CareersLink $res) ''

    $a = Find-AtsReference '<iframe src="https://boards.greenhouse.io/embed/job_board?for=exampleclinic"></iframe>' 'https://x.example.org/careers'
    Check 'ATS: Greenhouse iframe'      ('{0} {1} {2}' -f $a.Kind, $a.Ats, $a.Src.Token) 'supported Greenhouse exampleclinic'
    $a = Find-AtsReference '<a href="https://job-boards.eu.greenhouse.io/exampleclinic/jobs/5000000101">Apply</a>' 'https://x.example.org/careers'
    Check 'ATS: Greenhouse EU link'     ('{0} {1} {2}' -f $a.Kind, $a.Ats, $a.Src.Token) 'supported Greenhouse exampleclinic'
    $a = Find-AtsReference '<a href="https://recruiting.paylocity.com/recruiting/jobs/All/00000000-0000-0000-0000-0000000000aa/Example-Clinic">Openings</a>' 'https://x.example.org/careers'
    Check 'ATS: Paylocity link'         ('{0} {1}' -f $a.Kind, $a.Ats) 'supported Paylocity'
    $a = Find-AtsReference '<a href="https://www.paycomonline.net/v4/ats/web.php/jobs?clientkey=EXAMPLE">Jobs</a> <a href="https://boards.greenhouse.io/exampleclinic">GH</a>' 'https://x.example.org/careers'
    Check 'ATS: supported wins'         $a.Ats 'Greenhouse'
    $a = Find-AtsReference '<a href="https://jobs.jobvite.com/exampleclinic/jobs">Jobs</a>' 'https://x.example.org/careers'
    Check 'ATS: Jobvite link'           ('{0} {1} {2}' -f $a.Kind, $a.Ats, $a.Src.Board) 'supported Jobvite exampleclinic'
    $a = Find-AtsReference '<a href="https://app.jobvite.com/CompanyJobs/Careers.aspx?c=x">Jobs</a>' 'https://x.example.org/careers'
    $b = Find-AtsReference '<link rel="stylesheet" href="//rmkcdn.successfactors.com/0a1b2c3d/x.css" />' 'https://jobs.energy.example.com/content/About/?locale=en_US'
    Check 'ATS: SuccessFactors career site' ('{0} {1} {2}' -f $b.Kind, $b.Ats, $b.Src.BaseUrl) 'supported SuccessFactors https://jobs.energy.example.com'
    $b = Find-AtsReference '<a href="https://career4.successfactors.com/career?company=x">Jobs</a>' 'https://x.example.org/careers'
    Check 'ATS: SuccessFactors sign-in link' $b.Kind 'unsupported'
    $b = Find-AtsReference '<a href="https://career50.sapsf.com/career?company=x">Jobs</a>' 'https://x.example.org/careers'
    Check 'ATS: SuccessFactors sapsf link' ($null -ne $b -and $b.Ats -like 'SuccessFactors*') $true
    $b = Find-AtsReference $orHtml 'https://careers.hospital.example.com/en/sites/jobsearch'
    Check 'ATS: Oracle site on an own domain' ('{0} {1} {2}' -f $b.Kind, $b.Ats, $b.Src.BaseUrl) 'supported Oracle https://careers.hospital.example.com/en/sites/jobsearch'
    $b = Find-AtsReference '<a href="https://abcd.fa.us2.oraclecloud.com/hcmUI/faces/FndOverview">Staff</a>' 'https://x.example.org/careers'
    Check 'ATS: Oracle staff link'      ('{0} {1}' -f $b.Kind, ($b.Ats -like 'Oracle*')) 'unsupported True'
    $b = Find-AtsReference $efHtml 'https://apply.coffee.example.com/careers'
    Check 'ATS: Eightfold site on an own address' ('{0} {1} {2}' -f $b.Kind, $b.Ats, $b.Src.BaseUrl) 'supported Eightfold https://apply.coffee.example.com'
    $b = Find-AtsReference '<a href="https://www.eightfold.ai/privacy">Privacy</a>' 'https://x.example.org/careers'
    Check 'ATS: Eightfold link that is no board' ('{0} {1}' -f $b.Kind, ($b.Ats -like 'Eightfold*')) 'unsupported True'
    $b = Find-AtsReference '<a href="https://examplebuilders.taleo.net/careersection/2/jobsearch.ftl?lang=en&amp;x=1">Jobs</a>' 'https://x.example.org/careers'
    Check 'ATS: Taleo section'          ('{0} {1} {2}' -f $b.Kind, $b.Ats, $b.Src.BaseUrl) 'supported Taleo https://examplebuilders.taleo.net/careersection/2'
    $b = Find-AtsReference '<a href="https://phe.tbe.taleo.net/phe01/ats/careers/jobSearch.jsp">Jobs</a>' 'https://x.example.org/careers'
    Check 'ATS: Taleo Business Edition' ('{0} {1}' -f $b.Kind, $b.Ats) 'unsupported Taleo Business Edition'
    Check 'ATS: Jobvite link with no board' ('{0} {1}' -f $a.Kind, $a.Ats) 'unsupported Jobvite (no board name in the link)'
    $a = Find-AtsReference '<a href="https://www.paycomonline.net/v4/ats/web.php/jobs?clientkey=EXAMPLE">Apply</a>' 'https://x.example.org/careers'
    Check 'ATS: unsupported named'      ('{0} {1}' -f $a.Kind, $a.Ats) 'unsupported Paycom'
    $a = Find-AtsReference '<script src="https://careers-content.clearcompany.com/js/v1/career-site.js?siteId=x"></script>' 'https://x.example.org/careers'
    Check 'ATS: script source counts'   $a.Ats 'ClearCompany'
    $a = Find-AtsReference '' 'https://usr58.dayforcehcm.com/CandidatePortal/en-US/exampleclinic'
    Check 'ATS: the page URL itself'    ('{0} {1}' -f $a.Ats, $a.Src.Namespace) 'Dayforce exampleclinic'
    Check 'ATS: none on a plain page'   ($null -eq (Find-AtsReference '<p>Email your resume to us.</p>' 'https://x.example.org/careers')) $true

    Check 'words: generic tail dropped' ((Get-EmployerWord 'Harborview Example Services Association') -join ',') 'harborview,example'
    $gs = @(Get-DomainGuess 'Harborview Example Clinic')
    Check 'guess: run together first'   $gs[0] 'https://www.harborviewexampleclinic.org/'
    Check 'guess: without generic tail' ($gs -contains 'https://www.harborviewexample.org/') $true
    Check 'guess: without place name'   ($gs -contains 'https://www.exampleclinic.org/') $true
    Check 'guess: capped'               (@(Get-DomainGuess 'Harborview Example Clinic Of Westmark' -Max 3).Count) 3
    Check 'guess: blank name'           (@(Get-DomainGuess '').Count) 0

    Check 'namesake: title and city'    (Test-PageNamesEmployer $home1 'HARBORVIEW EXAMPLE CLINIC' 'Harborview') $true
    $elsewhere = '<html><head><title>Example Clinic | Eastgate</title></head><body>Eastgate, ZZ</body></html>'
    Check 'namesake: other city refused' (Test-PageNamesEmployer $elsewhere 'Example Clinic' 'Harborview') $false
    Check 'namesake: other name refused' (Test-PageNamesEmployer $home1 'Lakeside Dental Group' 'Harborview') $false
    Check 'namesake: no city given'     (Test-PageNamesEmployer $elsewhere 'Example Clinic' '') $true
    # Added 2026-11-20 (1.12.2): a two-word name guessed one generic word
    # ("Harborview Medical Center" -> medical.com) and, with no city to check,
    # half the words in the title was enough.
    $g2 = @(Get-DomainGuess 'Harborview Medical Center')
    Check 'guess: never one generic word'  (@($g2 | Where-Object { $_ -match '//www\.medical\.' }).Count) 0
    Check 'guess: two-word name keeps both' $g2[0] 'https://www.harborviewmedicalcenter.org/'
    Check 'guess: college not guessed'     (@(Get-DomainGuess 'Harborview College' | Where-Object { $_ -match '//www\.college\.' }).Count) 0
    Check 'guess: one-word name still guessed' (@(Get-DomainGuess 'Examplecorp')[0]) 'https://www.examplecorp.org/'
    $generic = '<html><head><title>Medical Supplies and Equipment</title></head><body>Shop now</body></html>'
    Check 'namesake: no city, half words refused' (Test-PageNamesEmployer $generic 'Harborview Medical Center' '') $false
    Check 'namesake: no city, all words kept' (Test-PageNamesEmployer '<title>Harborview Medical | Home</title>' 'Harborview Medical Center' '') $true

    Check 'browser: script shell'       (Test-PageNeedsBrowser '<div id="root"></div><noscript>Please enable JavaScript</noscript>' 1) $true
    Check 'browser: ordinary page'      (Test-PageNeedsBrowser $home1 4) $false
    Check 'browser: many links'         (Test-PageNeedsBrowser '<div id="app"></div>' 40) $false
    Check 'browser: no links at all'    (Test-PageNeedsBrowser '<html><body><script src="/bundle.js"></script></body></html>' 0) $true
    Check 'browser: a few links, no shell' (Test-PageNeedsBrowser '<p>Hello</p>' 6) $false
    Check 'unsupported list has names'  ((Get-UnsupportedAtsHost).Contains('Paycom')) $true
} else {
    Check 'finder needs the scout and the employer script' $false $true
}

# ---- SCOUT RUN END TO END, added 1.20.0 -------------------------------------
# The checks above call the scout's functions one at a time. The first live
# SuccessFactors probe failed all the same, because the script itself had not
# loaded the robots parser. These run the real script with the web cmdlet faked.
Write-Host "`n-- SCOUT: the whole script, against a fake SuccessFactors site --"
if (Test-Path -LiteralPath $scoutPath) {
    # The suite's own copies would hide a function the script forgot to load.
    # This is the last section, so nothing after it needs them.
    foreach ($fn in 'Test-RobotsAllowed', 'Get-EmployerNameKey') {
        if (Test-Path "Function:\$fn") { Remove-Item "Function:\$fn" }
    }
    # Held in one table: $script: inside the fake would mean the scout's own scope.
    $e2e = @{ Robots = "User-agent: *`nDisallow: /talentcommunity/"; Calls = @(); Feed = $false }
    function Invoke-WebRequest {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
            Justification = 'Test stand-in for the web cmdlet, so the scout runs with no network.')]
        param($Uri, $UserAgent, [switch]$UseBasicParsing, $TimeoutSec, $MaximumRedirection, $OperationTimeoutSeconds)
        $null = $UserAgent, $UseBasicParsing, $TimeoutSec, $MaximumRedirection, $OperationTimeoutSeconds
        $e2e.Calls += [string]$Uri
        $body = switch -Wildcard ([string]$Uri) {
            '*/robots.txt' { $e2e.Robots }
            '*/search/*'   { if ($e2e.Feed) { '<html></html>' } else { $sfList1 } }
            '*/sitemap.xml' { $sfFeed }
            '*/en/sites/*' { $orHtml }
            '*/careersection/2/jobsearch.ftl*' { $tlNewHtml }
            '*/careersection/9/jobsearch.ftl*' { $tlOldHtml }
            'https://apply.coffee.example.com/careers' { $efHtml }
            '*/careers'    { '<link rel="stylesheet" href="//rmkcdn.successfactors.com/0a1b2c3d/x.css" /><p>Careers at Example Energy</p>' }
            default        { throw "HTTP 404 from the fake site $Uri" }
        }
        [pscustomobject]@{ Content = $body; BaseResponse = $null }
    }
    function Invoke-RestMethod {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
            Justification = 'Test stand-in for the web cmdlet, so the scout runs with no network.')]
        param($Uri, $Method, $UserAgent, $TimeoutSec, $OperationTimeoutSeconds, $Headers, $Body, $ContentType)
        $null = $Method, $UserAgent, $TimeoutSec, $OperationTimeoutSeconds, $Headers, $ContentType
        $e2e.Calls += [string]$Uri
        if ([string]$Uri -like 'https://examplebuilders.taleo.net/*portal=555000111' -and $Body -like '*"pageNo":1*') { return $tlPage1 }
        if ([string]$Uri -like 'https://apply.coffee.example.com/api/pcsx/*') { throw 'HTTP 403 from the fake API' }
        if ([string]$Uri -like 'https://apply.coffee.example.com/api/apply/v2/jobs[?]domain=coffee.example.com&*') { return $efV2 }
        if ([string]$Uri -notlike 'https://abcd.fa.us2.oraclecloud.com/*siteNumber=CX_3002,*') { throw "HTTP 404 from the fake API $Uri" }
        return $orList1
    }
    $e2eDir = Join-Path ([IO.Path]::GetTempPath()) ('jobsweep-scout-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $e2eDir
    $e2eProfile = @((Join-Path (Split-Path -Parent $SweepScript) 'JobSweep.targeting.example.psd1'), (Join-Path $e2eDir 'sources.psd1'))
    try {
        "@{ LocationInclude = @('Harborview'); Sources = @(@{ Provider='Lever'; Company='Example Fintech'; Token='example-fintech' }) }" | Set-Content -LiteralPath $e2eProfile[1]
        $e2eRun = {
            param([hashtable]$With)
            $o = Join-Path $e2eDir 'out.json'
            & $scoutPath @With -ProfilePath $e2eProfile -ThrottleMs 0 -OutFile $o 6>$null
            $j = Get-Content -LiteralPath $o -Raw | ConvertFrom-Json
            return @($j)[0]
        }
        $e = & $e2eRun @{ Url = 'https://jobs.energy.example.com/search/?q=&sortColumn=referencedate' }
        Check 'scout run: board answers'      ('{0}|{1}|{2}' -f $e.Status, $e.Provider, $e.Postings) 'new|SuccessFactors|3'
        Check 'scout run: robots.txt first'   $e2e.Calls[0] 'https://jobs.energy.example.com/robots.txt'
        Check 'scout run: paste-ready line'   $e.Entry "@{ Provider='SuccessFactors'; Company='jobs.energy.example.com'; BaseUrl='https://jobs.energy.example.com' }"
        $e2e.Feed = $true
        $e = & $e2eRun @{ Url = 'https://jobs.energy.example.com/search/?q=&sortColumn=referencedate' }
        Check 'scout run: job feed when there are no rows' ('{0}|{1}' -f $e.Status, $e.Postings) 'new|4'
        $e2e.Feed = $false
        $e2e.Robots = "User-agent: *`nDisallow: /search/"; $e2e.Calls = @()
        $e = & $e2eRun @{ Url = 'https://jobs.energy.example.com/search/?q=&sortColumn=referencedate' }
        Check 'scout run: blocked by robots'  ('{0}|{1}' -f $e.Status, $e.Note) 'no answer|no answer: blocked by robots'
        Check 'scout run: blocked page not requested' (@($e2e.Calls | Where-Object { $_ -like '*/search/*' }).Count) 0
        $e2e.Robots = ''
        $e = & $e2eRun @{ Url = 'https://careers.hospital.example.com/en/sites/jobsearch/jobs' }
        Check 'scout run: Oracle site, number from its page' ('{0}|{1}|{2}' -f $e.Status, $e.Postings, $e.Entry) "new|5|@{ Provider='Oracle'; Company='careers.hospital.example.com'; BaseUrl='https://careers.hospital.example.com/en/sites/jobsearch' }"
        $e = & $e2eRun @{ Url = 'https://apply.coffee.example.com/careers/job/481000000001' }
        Check 'scout run: Eightfold site, second list address' ('{0}|{1}|{2}' -f $e.Status, $e.Postings, $e.Entry) "new|1|@{ Provider='Eightfold'; Company='apply.coffee.example.com'; BaseUrl='https://apply.coffee.example.com' }"
        $e2e.Robots = "User-agent: *`nDisallow: /`nAllow: /careers"; $e2e.Calls = @()
        $e = & $e2eRun @{ Url = 'https://apply.coffee.example.com/careers/job/481000000001' }
        Check 'scout run: Eightfold list blocked by robots, not asked' ('{0}|{1}|{2}' -f $e.Status, $e.Note, @($e2e.Calls | Where-Object { $_ -like '*/api/*' }).Count) 'no answer|the postings list is blocked by robots|0'
        $e2e.Robots = ''
        $e = & $e2eRun @{ Url = 'https://examplebuilders.taleo.net/careersection/2/jobdetail.ftl?job=BLD0001' }
        Check 'scout run: Taleo newer section' ('{0}|{1}|{2}' -f $e.Status, $e.Postings, $e.Entry) "new|5|@{ Provider='Taleo'; Company='examplebuilders.taleo.net'; BaseUrl='https://examplebuilders.taleo.net/careersection/2' }"
        $e = & $e2eRun @{ Url = 'https://examplebuilders.taleo.net/careersection/9/jobsearch.ftl' }
        Check 'scout run: Taleo older section' ('{0}|{1}|{2}' -f $e.Status, $e.Postings, $e.Note) 'new|3|titles from the first 2 only'
        $e2e.Robots = "User-agent: *`nDisallow: /careersection/rest/"; $e2e.Calls = @()
        $e = & $e2eRun @{ Url = 'https://examplebuilders.taleo.net/careersection/2/jobsearch.ftl' }
        Check 'scout run: Taleo list blocked by robots, not asked' ('{0}|{1}' -f $e.Note, @($e2e.Calls | Where-Object { $_ -like '*/rest/*' }).Count) 'the postings list is blocked by robots|0'
        $e2e.Robots = ''
        $csv = Join-Path $e2eDir 'employers.csv'
        "company,website,careers_url,city`nExample Energy,,https://jobs.energy.example.com/careers,Harborview" | Set-Content -LiteralPath $csv
        $e = & $e2eRun @{ EmployerCsv = $csv }
        Check 'finder run: site known by its page' ('{0}|{1}' -f $e.Status, $e.Entry) "new|@{ Provider='SuccessFactors'; Company='Example Energy'; BaseUrl='https://jobs.energy.example.com' }"
    } finally {
        Remove-Item -LiteralPath $e2eDir -Recurse -Force
        Remove-Item Function:\Invoke-WebRequest, Function:\Invoke-RestMethod
    }
}


# ---- SWEEP RUN END TO END, added 1.23.1 --------------------------------------
# The whole collector, three runs against two fake Workday employers that use the
# same number, starting from a state file written before 1.23.1.
Write-Host "`n-- SWEEP: the whole script, state carried over between runs --"
$swDir = Join-Path ([IO.Path]::GetTempPath()) ('jobsweep-run-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path (Join-Path $swDir 'Sweeps') -Force
$swState = Join-Path (Join-Path $swDir 'Sweeps') '_seen.json'
$swFake = @{ clinic = @('X-1', 'X-2'); museum = @('X-2') }
function Invoke-WebRequest {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'Test stand-in for the web cmdlet, so the collector runs with no network.')]
    param($Uri, $Method, $UserAgent, $Body, $ContentType, $TimeoutSec, $OperationTimeoutSeconds, $Headers, $WebSession, [switch]$UseBasicParsing)
    $null = $Method, $UserAgent, $ContentType, $TimeoutSec, $OperationTimeoutSeconds, $Headers, $WebSession, $UseBasicParsing
    $ids = if ([string]$Uri -match '/cxs/(\w+)/') { $swFake[$Matches[1]] }
    $start = [int]($Body | ConvertFrom-Json).offset
    $rows = if ($start -eq 0) { foreach ($i in $ids) { [pscustomobject]@{ title = 'Night Baker'; externalPath = "/job/Harborview/Night-Baker_$i"; locationsText = 'Harborview, WM'; postedOn = 'Posted Today'; bulletFields = @($i) } } }
    $json = ConvertTo-Json -Depth 5 -Compress -InputObject ([pscustomobject]@{ total = @($ids).Count; jobPostings = @($rows) })
    [pscustomobject]@{ RawContentStream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($json)) }
}
try {
    $swProfile = Join-Path $swDir 'sources.psd1'
    "@{ LocationInclude = @('Harborview'); Sources = @(@{ Provider='Workday'; Company='Example Clinic'; WdHost='https://clinic.wd1.myworkdayjobs.com'; Tenant='clinic'; Site='Jobs'; ThrottleMs=1 }, @{ Provider='Workday'; Company='Example Museum'; WdHost='https://museum.wd1.myworkdayjobs.com'; Tenant='museum'; Site='Jobs'; ThrottleMs=1 }) }" | Set-Content -LiteralPath $swProfile
    $swRun = {
        param([switch]$DryRun)
        Get-ChildItem -LiteralPath (Join-Path $swDir 'Sweeps') -Filter 'sweep-*.csv' | Remove-Item
        & $SweepScript -OutputRoot $swDir -DryRun:$DryRun -ProfilePath @((Join-Path (Split-Path -Parent $SweepScript) 'JobSweep.targeting.example.psd1'), $swProfile) *> $null
        $csv = @(Get-ChildItem -LiteralPath (Join-Path $swDir 'Sweeps') -Filter 'sweep-*-screened.csv')
        if ($csv.Count) { (@(Import-Csv -LiteralPath $csv[0].FullName) | ForEach-Object { "$($_.Company) $($_.ReqId)" }) -join ', ' } else { 'nothing new' }
    }
    '{ "Workday|X-1": "2025-12-01-0900", "Workday|X-2": "2025-12-01-0900" }' | Set-Content -LiteralPath $swState
    Check 'sweep run: a dry run leaves the old state alone' ('{0}|{1}' -f (& $swRun -DryRun), ((Get-Content -LiteralPath $swState -Raw) -like '*_scope*')) 'Example Clinic X-2, Example Museum X-2|False'
    Check 'sweep run: old state honoured, shared number shown' (& $swRun) 'Example Clinic X-2, Example Museum X-2'
    Check 'sweep run: nothing new the second time' (& $swRun) 'nothing new'
    $swFake.museum = @('X-2', 'X-1')
    Check 'sweep run: an employer''s new posting with a used number is found' (& $swRun) 'Example Museum X-1'
    '{ "Workday|X-1": "2025-12-01-0900" }' | Set-Content -LiteralPath $swState
    $swFake.clinic = @('X-1'); $swFake.museum = @()
    Check 'sweep run: a quiet day carries the state over' ('{0}|{1}' -f (& $swRun), (Get-Content -LiteralPath $swState -Raw | ConvertFrom-Json).'Workday|clinic|X-1') 'nothing new|2025-12-01-0900'
} finally {
    Remove-Item Function:\Invoke-WebRequest
    Remove-Item -LiteralPath $swDir -Recurse -Force
}

} catch {
    $fail++
    $stoppedBy = "suite stopped at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)"
    Write-Host "  FAIL  $stoppedBy" -ForegroundColor Red
}

$skipNote = if ($skipped -gt 0) { "   SKIPPED $skipped example-geography checks (not the example profile -- cover your own places in Test-JobSweepProfile.ps1)" } else { '' }
Write-Host ("`nPASS {0}   FAIL {1}{2}" -f $pass, $fail, $skipNote)
if ($ResultPath) {
    [ordered]@{
        Pass = $pass; Fail = $fail; Skipped = $skipped
        Profile = (($ProfilePath | ForEach-Object { Split-Path $_ -Leaf }) -join ' + ')
    } | ConvertTo-Json -Compress | Set-Content -LiteralPath $ResultPath -Encoding utf8
}
if (-not $ResultPath) {
    # A -BothEditions child leaves the banner to the parent, which prints one for both.
    . (Join-Path $PSScriptRoot 'JobSweep.Summary.ps1')
    $row = [pscustomobject][ordered]@{
        Edition = $PSVersionTable.PSEdition; Version = "$($PSVersionTable.PSVersion)"
        Profile = (($ProfilePath | ForEach-Object { Split-Path $_ -Leaf }) -join ' + ')
        Pass = $pass; Fail = $fail; Skipped = $skipped
        Result = $(if ($fail -gt 0) { 'FAIL' } else { 'PASS' })
    }
    if ($stoppedBy) { $row | Add-Member -NotePropertyName Note -NotePropertyValue $stoppedBy }
    Write-JobSweepSummary -Script 'Test-JobSweepFilters.ps1' -Target $SweepScript -Rows @($row) -Pass $pass -Fail $fail -Skip $skipped
}
if ($fail -gt 0) { exit 1 }
