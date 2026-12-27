<#
.SYNOPSIS
    Collects IT job postings from first-party employer boards, screens them against
    your own title and geography rules, and reports only postings not seen on a prior run.

.DESCRIPTION
    Mechanical layer of the job sweep. Sources ONLY first-party employer boards whose robots.txt permits it --
    no LinkedIn, Indeed, Dice, Glassdoor or NEOGOV/governmentjobs. Those are hostile to scripting, against
    their terms, and are the sources that produce stale listings that outlive the
    requisition.

    Every run writes a timestamped log to <OutputRoot>\Sweeps\logs and exits with a
    status code, so an unattended failure is visible in Task Scheduler's Last Run
    Result and diagnosable from the log afterwards.

    Writes three files per run into <OutputRoot>\Sweeps:
        sweep-<date>-candidates.csv   postings that passed screening (summary)
        sweep-<date>-candidates.json  the same postings WITH full description text
        sweep-<date>-screened.csv     postings that were filtered out, and why

    The .json is the file to hand to Claude for the judgement pass -- it carries the
    full requirement text, so nothing needs re-fetching.

    State lives in <OutputRoot>\Sweeps\_seen.json. Requisitions already in state are
    not reported again.

    Postings you have applied to go in <OutputRoot>\Sweeps\_applied.txt, one per
    line: Source|ReqId from a candidates file's Source and ReqId columns
    (iCIMS|1234), or the posting URL. Lines starting with # are comments. A
    listed posting is screened out as "already applied", so a repost or a req
    found elsewhere does not come back.

.PARAMETER OutputRoot
    Folder to write Sweeps\ into. Overrides OutputRoot in your local profile; with
    neither set, Sweeps\ goes beside this script, or in Documents\JobSweep when
    JobSweep is installed as a module.

.PARAMETER Source
    Run only one provider: Greenhouse, Lever, Workday, Microsoft, ADP, iCIMS,
    UltiPro, Dayforce, Rippling, Paylocity, ApplicantPro, SmartRecruiters,
    Ashby, Jobvite, SuccessFactors, Oracle, Eightfold or Taleo. Omit for all.

.PARAMETER DryRun
    Fetch, screen and report, but do NOT update the seen-state file. Safe to re-run.

.PARAMETER SkipDetail
    Skip per-posting description fetches. Much faster, but degree and driver's-licence
    screening cannot run, so everything lands in candidates for manual reading.

.PARAMETER ProfilePath
    Profile files to use instead of your own, applied in order. Defaults to
    JobSweep.targeting.psd1 plus JobSweep.local.psd1 beside this script, or in
    Documents\JobSweep when JobSweep is installed as a module.

.PARAMETER MaxAttempts
    Attempts per HTTP request before giving up. Retries cover HTTP 429, 408 and 5xx
    plus bare network faults, with exponential backoff that honours Retry-After.
    Once two sites of one job system have had no address, the rest get one attempt.
    Default 5.

.PARAMETER WorkdayMaxPostings
    The most postings to read from one Workday employer. Default 2000.

.PARAMETER LogRetentionDays
    Age at which old log files are deleted from Sweeps\logs. Default 30.

.EXAMPLE
    .\Invoke-JobSweep.ps1 -Source Greenhouse -DryRun
    Smoke-test one provider without touching state. Start here.

.EXAMPLE
    .\Invoke-JobSweep.ps1
    Full run. Suitable for a scheduled task.

.NOTES
    Written 2026-09-07.
    Revised 2026-09-08 (morning): fixed a StrictMode .Count fault, dropped the NEOGOV
    provider on robots.txt grounds, repointed Microsoft at the current
    apply.careers.microsoft.com/api/pcsx endpoints, added progress output.
    Revised 2026-09-08 (after a scheduled run hit HTTP 429 on Microsoft): every request
    now retries with exponential backoff and honours Retry-After, Microsoft is throttled
    to 1500 ms between calls, everything is written to a timestamped log under
    Sweeps\logs, and the script exits with a code Task Scheduler can report.

    EXIT CODES
        0  clean run
        1  finished, but with warnings or a provider failure -- read the log
        2  aborted on an unhandled error -- read the log

    Revised 2026-09-09: ADP WorkforceNow provider added (for a legal-technology employer),
    plus information-governance and eDiscovery title keywords.

    1.1.0 (2026-10-20): default OutputRoot changed to a new folder.
    1.2.0 (2026-10-20): no personal path in the script. OutputRoot is now a local
    profile key (%VAR% expanded); the fallback is the script's own folder.
    1.2.1 (2026-10-20): a profile that fails to load now reports its own error, logs
    beside the script and exits 2, instead of "Write-Log is not recognized".
    1.2.2 (2026-10-20): changelog wording only.
    1.2.3 (2026-10-20): Test-JobSweepFilters.ps1 -BothEditions runs the suite under
    Windows PowerShell 5.1 and PowerShell 7, failing if either fails or is missing.
    1.3.0 (2026-10-21): prompts\build-tracking-board.md, a Claude prompt that turns
    the candidates .json files and your criteria into a job tracking board.
    1.3.1 (2026-10-21): GitHub Actions workflow runs the filter suite under 5.1 and
    7 on every push to main and every pull request.
    1.3.2 (2026-10-21): workflow moves to actions/checkout@v7 (Node 24); v4 ran on
    the deprecated Node 20.
    1.3.3 (2026-10-21): build-tracking-board.md gains three rules from retrofitting a
    real board -- date added never after date applied, tags wrap at phone width,
    and a strong-match threshold check after scoring.
    1.3.4 (2026-10-21): CLAUDE.local.md is gitignored -- personal Claude Code
    instructions with local paths stay out of the public repo.
    1.3.5 (2026-10-22): SECURITY.md (private vulnerability reporting) and a
    Dependabot config that keeps the workflow's GitHub Actions up to date.
    1.3.6 (2026-10-22): lints clean under PSScriptAnalyzer. Empty catch blocks now
    log a Write-Verbose reason; PSScriptAnalyzerSettings.psd1 documents the rules.
    1.3.7 (2026-10-22): Test-JobSweepLint.ps1 lints the repo as CI does; a lint job
    now runs it on 5.1 and 7 and fails on errors and warnings.
    1.3.8 (2026-10-22): privacy pass. Example geography is a fictional state;
    a blocked remote posting no longer names Washington; iCIMS location parsing
    covers every US state; README section for the tracking-board prompt.
    1.3.9 (2026-10-23): CLAUDE.md -- repo rules for Claude Code sessions (review,
    versioning, signing, both-edition tests, privacy) travel with the repo.
    1.3.10 (2026-10-31): tracking-board prompt -- date-based filters such as
    "Posted this week" are worked out by the page on each load, never stored.
    1.3.11 (2026-11-03): Get-PayRange decodes HTML and reads five more pay shapes
    (k figures, Min/Max lines, unit-first and labelled hourly bands, USD before each
    figure); real sweeps had left Pay blank on 47 postings that stated it. The
    tracking-board prompt reads blank Pay from Content and flags a blank Location.
    1.3.12 (2026-11-03): docs -- an example tracking board for a fictional job
    seeker in Westmark, with screenshots in the README. No code changes.
    1.4.0 (2026-11-03): Dayforce provider -- CSRF token and web session, paged
    search, pay from the detail call when the text gives none. Invoke-Json takes
    -Headers and -WebSession. Test summary shows profiles and counts. A -Source
    with no matching profile entry is an error, not "No postings retrieved".
    1.5.0 (2026-11-03): clearance screen. ClearanceScreen = drop / check / off in
    the local profile; a path to a clearance, or a preference, is always a CHECK.
    1.6.0 (2026-11-03): Find-JobSweepSources.ps1, a source scout that turns
    careers URLs and company names into Sources entries. Example profile Workday
    and iCIMS entries use the keys the collector reads (WdHost, BaseUrl).
    1.6.1 (2026-11-09): a row missing a title no longer loses a whole Workday,
    Greenhouse or Lever source. 429 backs off 15/30/60 s and reads an HTTP-date
    Retry-After; a lost Microsoft query is named NOT COLLECTED. UNDER-COLLECTED
    fires only when rows are missing beyond the ones deliberately skipped.
    1.6.2 (2026-11-10): README: How this is built. No code changes.
    1.7.0 (2026-11-10): Rippling provider (ats.rippling.com) -- paged v2 list with
    the v1 list as failover, one posting per id, description, posted date and pay
    from each survivor's own record. The scout reads Rippling URLs and probes them.
    1.8.0 (2026-11-13): Paylocity provider (recruiting.paylocity.com) -- the job
    list from the public board page's embedded JSON, description and Salary
    Description from each survivor's own page. Tests, lint and the scout end with
    a coloured summary banner; lint gains -BothEditions.
    1.8.1 (2026-11-16): a Microsoft query that runs out of 429 retries is read
    again after the other sources, from the row where it stopped, after a
    cool-off (RetryCoolOffSec, default 120 s). On PowerShell 7.4+ a response body
    that stops arriving now times out (-OperationTimeoutSeconds) instead of
    stalling the run.
    1.8.2 (2026-11-16): the 1.8.1 code, released under a new number. The first
    v1.8.1 tag was pushed on the wrong commit, and immutable releases reserve a
    deleted release's tag name, so 1.8.1 has no release. No code changes.
    1.8.3 (2026-11-18): Microsoft "Technical Support Engineer" titles in the
    [Technical Support Engineering] discipline are excluded (customer support).
    A Microsoft query that gives up but is queued for the retry pass logs a WARN,
    not an ERROR, and the retry pass ends with one "Microsoft complete" or
    "Microsoft INCOMPLETE" line. -NoTypeInformation is passed only on 5.1.
    1.8.4 (2026-11-19): well-being and wellness titles are excluded. A hospital's
    "Well-being Support Specialist" had matched 'support specialist'.
    1.8.5 (2026-11-19): aerospace engineering titles are excluded (avionics,
    spacecraft, propulsion, fluid, RF, GN&C, safety and reliability and others).
    They had matched 'systems engineer'.
    1.9.0 (2026-11-19): ApplicantPro provider (<tenant>.applicantpro.com, now
    isolved Talent Acquisition) -- the job list as JSON from the board's own
    /core/jobs/<domainId> call, with the sitemap and each posting's JobPosting
    block as failover; description from each survivor's JobPosting block.
    1.9.1 (2026-11-19): ADP employers on workforcenow.cloud.adp.com. Optional
    AdpHost on an ADP source; on a 404 the collector tries the other ADP host.
    1.10.0 (2026-11-19): employer discovery. Find-JobSweepEmployers.ps1 lists
    employers in your zone from public datasets; new Discovery profile key.
    1.10.1 (2026-11-19): Discovery.NameExclude drops employers by name
    (foundations, pass-through funds, units that hire through a parent).
    1.11.0 (2026-11-19): careers-page finder. Find-JobSweepSources.ps1
    -EmployerCsv finds each employer's careers page and the applicant-tracking
    system behind it; the scout also reads legacy Dayforce CandidatePortal URLs.
    1.11.1 (2026-11-20): client-care support titles are excluded (crisis,
    client, family, resident, clinical and member support specialists). They had
    matched 'support specialist'. Client support with IT in the title is kept.
    1.12.0 (2026-11-20): employer discovery: Discovery.IndustryExclude drops
    kinds of employer (consultancies, for example) from any dataset; your own
    CSV keeps its source_dataset (such as 'manual') and its in_zone (true or
    false wins over ZIP and city); NTEE H and U are labelled research institutes.
    1.12.1 (2026-11-20): housing support and NICU titles are excluded. They had
    matched 'support specialist'.
    1.12.2 (2026-11-20): the careers-page finder no longer guesses a website
    from one generic word, and with no city to check it needs every word of the
    name in the page title.
    1.13.0 (2026-11-21): ADP MyJobs career sites (myjobs.adp.com/<name>/cx). An
    ADP source with MyJobs='<name>' reads the site's settings for its token and
    the job list from my.adp.com; the scout and finder recognise the URL.
    1.14.0 (2026-11-23): SmartRecruiters provider (careers.smartrecruiters.com/
    <Board>). The Posting API is closed to crawlers by robots.txt, so the board
    is read from its public career-site pages and their own paging, and each
    survivor's place, date and description from its posting page's microdata.
    1.15.0 (2026-11-23): degree screen. DegreeScreen = drop / check / off in the
    local profile; a degree stated with no equivalency clause is dropped, flagged
    (the default, as before) or ignored. A misspelt value stops the run.
    1.15.1 (2026-11-23): an asset-manager title that TitleProtect kept is dropped
    after the detail fetch when it is about property, not IT: housing or real-
    estate words in the title, or two or more in the text with no IT asset words.
    1.16.0 (2026-11-24): applied list. Sweeps\_applied.txt holds one posting per
    line, as Source|ReqId (the seen-state key) or the posting's URL; a match is
    screened out as "already applied" before any other screen.
    1.16.1 (2026-11-30): degree check reads "BS or BA", "B.S. or B.A." and
    "BS degree"; such a posting was read as asking for no degree at all.
    1.16.2 (2026-11-30): a licensing title that TitleProtect kept is dropped after
    the detail fetch when it is about brands or consumer products, not software:
    a product word in the title, or two or more brand-licensing words in the text
    with no software-licensing words.
    1.16.3 (2026-12-08): "Systems and Network Administrator" (and "Network and
    Systems", "System/Network Admin") is a target title; the words between split
    'systems administrator', so it matched no target keyword.
    1.16.4 (2026-12-08): structural, civil, mechanical and geotechnical engineer
    or design titles are excluded; a data center building's structural engineer
    matched 'infrastructure'.
    1.17.0 (2026-12-09): Ashby provider (jobs.ashbyhq.com/<Board>), read through
    Ashby's public job-board API in one call, with a USD pay band from its
    compensation block; the scout and finder recognise Ashby URLs.
    1.17.1 (2026-12-09): iCIMS reads a non-US "Job Locations" code (UK-London,
    CA-ON-Toronto) into Location as "City, Country", so LocationExclude drops it;
    a blank location had let a London posting through as "not stated".
    1.17.2 (2026-12-14): the summary every test script, lint run and scout
    prints ends with a blank line after the RESULT bar.
    1.17.3 (2026-12-14): Posted is a yyyy-MM-dd date for ADP (WorkforceNow and
    MyJobs), Greenhouse and UltiPro on both editions; PowerShell 7 had printed
    their timestamps as "12/03/2026 22:14:00".
    1.17.4 (2026-12-14): the scout and finder recognise EU-hosted Greenhouse
    boards (job-boards.eu.greenhouse.io), which the same Greenhouse API serves.
    1.17.5 (2026-12-15): Posted is a yyyy-MM-dd date for every provider. iCIMS,
    Rippling and Dayforce still wrote full timestamps, Lever wrote epoch
    milliseconds, and detail-page fill-ins skipped the 1.17.3 conversion.
    1.17.6 (2026-12-15): Test-ProviderLicensing drops a licensing title about
    licensing clinicians or care providers, not software ("Licensing Senior
    Associate" at a clinic matched the bare 'licensing' include).
    1.18.0 (2026-12-15): PayFloor and TravelMax in the local profile. A posting
    whose stated pay tops out below PayFloor (yearly; hourly at 2,080 hours), or
    that states more travel than TravelMax percent, is screened out. Both are off
    until set, and a posting that states neither is kept.
    1.19.0 (2026-12-25): Jobvite provider (jobs.jobvite.com/<Board>), read from the
    board's search pages, with date, places, pay and text from each survivor's own
    page; the scout and finder recognise Jobvite URLs.
    1.20.0 (2026-12-25): SuccessFactors provider for an SAP SuccessFactors career
    site on the employer's own address (BaseUrl), read from its search pages, or
    from its job feed where those have no rows to read, with the posting pages as
    failover; the scout and finder recognise it.
    1.21.0 (2026-12-25): Oracle provider for an Oracle Cloud HCM career site
    (BaseUrl, up to /sites/<name>), read from its REST API with the site number and
    host its page names; the scout and finder recognise it.
    1.22.0 (2026-12-25): Eightfold provider for an Eightfold career site (BaseUrl),
    read from whichever of its two list addresses the site answers on, narrowed by
    Locations and Queries, with the site map as failover; the scout and finder
    recognise it.
    1.22.1 (2026-12-25): Get-PayRange reads "between $X and $Y" and a range in plain
    numbers with USD, both only after a pay word in the same sentence, and an hourly
    "pay scale" with no unit.
    1.23.0 (2026-12-25): Taleo provider for an Oracle Taleo career section (BaseUrl,
    https://<co>.taleo.net/careersection/<section>), both the newer kind that lists
    postings as JSON and the older kind that keeps them in the page, with the site map
    and posting pages as failover; the scout and finder recognise it.
    1.23.1 (2026-12-26): a posting is remembered by its employer as well as its number.
    Two employers using the same number used to hide the second one's posting as already
    seen. An existing _seen.json is carried over as each employer is next read.
    1.23.2 (2026-12-26): every page of a SmartRecruiters board is read. A board shown as
    one long list stopped at its first page with no warning, and a group whose name is a
    place never got past the postings the board page shows.
    1.23.3 (2026-12-26): a Dayforce posting is remembered by its own id. Employers list
    several postings under one requisition number, and once one of them was seen the
    others were hidden. Copies of one posting are reported once. Pay is also found on an
    employer's second and later boards.
    1.23.4 (2026-12-26): ADP MyJobs employers are read in full. One posting with a city
    and no state stopped the whole employer, and reading stopped at 600 postings. A
    posting abroad now names its country, and one with several places is kept for you to judge.
    1.23.5 (2026-12-26): accented letters and dashes come through on Windows PowerShell 5.1
    for every provider read as JSON. Greenhouse, Rippling, ADP MyJobs and others name no
    character set, and 5.1 then took the text as Latin-1.
    1.23.6 (2026-12-26): Jobvite boards whose rows are one link around the title and the
    place are read. They used to fail with "none could be read".
    1.23.7 (2026-12-27): Lever postings are read in full: every place instead of the first
    one, the remote setting, the employer's pay range, and the closing text.
    1.24.0 (2026-12-27): when a Greenhouse, Lever or Ashby job list stops answering, the
    employer's public job page is read instead and a warning says so.
    1.24.1 (2026-12-27): pay with USD after the first figure ("$71,500 USD to $93,500 USD")
    is found.
    1.24.2 (2026-12-27): Greenhouse postings show the date they were first published, not the
    last edit, and their text is plain text instead of HTML.
    2.0.0 (2026-12-27): JobSweep is also a module on the PowerShell Gallery, with your
    profile and sweeps in Documents\JobSweep. Initialize-JobSweep sets up a first profile.
    A profile that leaves out an optional list no longer stops the run partway.
    2.0.1 (2026-12-27): a job system whose sites can't be found no longer holds up the
    sweep. After two of its sites fail that way, the rest are tried once each.

    Greenhouse, Workday and Microsoft dry runs verified working 2026-09-08.
    Requires PowerShell 5.1 or later. No modules, no authentication.
#>

[CmdletBinding()]
param(
    # Resolved after the profiles load: this parameter, else OutputRoot in a
    # profile, else the folder this script lives in (Documents\JobSweep for the module).
    [string] $OutputRoot,
    [ValidateSet('Greenhouse','Lever','Workday','Microsoft','ADP','iCIMS','UltiPro','Dayforce','Rippling','Paylocity','ApplicantPro','SmartRecruiters','Ashby','Jobvite','SuccessFactors','Oracle','Eightfold','Taleo')]
    [string] $Source,
    [switch] $DryRun,
    [switch] $SkipDetail,
    [int]    $MaxAttempts = 5,
    [int]    $WorkdayMaxPostings = 2000,
    [int]    $LogRetentionDays = 30,

    # One or more .psd1 profile files overlaid onto the built-in defaults,
    # applied in order. Defaults to JobSweep.targeting.psd1 plus
    # JobSweep.local.psd1 beside this script (in Documents\JobSweep for the module).
    [string[]] $ProfilePath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { Write-Verbose "TLS 1.2 not set, using the runtime default: $($_.Exception.Message)" }

# A courteous User-Agent is good manners to an API you are polling, and some
# providers rate-limit an unidentified client harder. It is also the one string in
# this script that leaves your machine on every request, so it belongs in your
# LOCAL profile, not here. Set UserAgent there; this generic default is the fallback.
$JobSweepVersion = '2.0.1'
$UserAgent = "JobSweep/$JobSweepVersion (+https://github.com/riffmillar-itadmin/jobsweep)"
$PolitenessMs = 400     # default pause between requests
$MaxPerQuery  = 60      # Microsoft: stop after this many results per query/location combo

# Run state -- drives the summary and the exit code Task Scheduler reports
$script:RunErrors   = 0
$script:RunWarnings = 0
$script:RunStart    = Get-Date
$script:LogFile     = $null
$script:ExitCode    = 0
$script:Throttle    = $PolitenessMs   # per-provider override, set in the source loop
$script:DayforceSessions = @{}         # namespace -> session and CSRF header, see Get-DayforceSession
$EightfoldMax = 3000    # Eightfold: stop after this many postings per search, 300 requests
$TaleoMax     = 3000    # Taleo: the same, 120 requests on a newer section
$script:MicrosoftRetry   = @()          # queries that ran out of retries, see Invoke-MicrosoftRetryPass
$script:RetryLater       = $false       # true while a give-up will be retried later in the run, see Get-GiveUpLevel
$script:WebTimeout       = $null        # set once Get-WebTimeoutParameter is defined, see HELPERS

# ============================================================================
#  CONFIGURATION -- edit this block, not the logic below
# ============================================================================

$Config = @{

    # ---------------------------------------------------------------------
    # BUILT-IN DEFAULTS. Generic signal knowledge, not a search profile:
    # how to recognise a remote posting and how to tell an operations role
    # from a developer one. Reusable by anyone; no personal tuning here.
    #
    # The search profile -- titles, geography, employers -- is overlaid from
    # the .psd1 files at run time by Merge-JobSweepProfile below. A key
    # present in a profile REPLACES the default wholesale, so a list can be
    # shortened as well as extended.
    # ---------------------------------------------------------------------

    RemotePatterns = @(
        '\bremote\b','work from home','\bwfh\b','\bvirtual\b','\banywhere\b',
        'home[- ]based','telecommut','distributed'
    )

    # ---- REMOTE STATED IN THE TITLE, added 2026-09-21.
    #
    # A healthcare employer files every req against its out-of-state head office,
    # including "Engineer, Endpoint - Remote". The location field named the head
    # office and nothing else, so the posting died on "location out of scope" -- a fully
    # remote req squarely in the target title family, screened out by a head-office
    # address. Employers on Workday do this routinely; the title is the only place
    # the remote arrangement appears in the list payload.
    #
    # This list is DELIBERATELY NARROWER than RemotePatterns. A location string is
    # a place and reads unambiguously; a title is a job name, and three of the
    # RemotePatterns entries are ordinary title words -- "Distributed Systems
    # Engineer" is not a remote job, "Virtual Desktop Engineer" is not a remote
    # job, and "anywhere" turns up in marketing copy. Only phrases that can ONLY
    # mean a work arrangement belong here.
    #
    # Measured before adding: across the screened lists of 09-09, 09-18 and 09-21
    # (800 rows) this rescues exactly 1 posting -- the endpoint req above --
    # and creates 0 false positives. The other title matches were all "Virtual
    # Family Nurse Practitioner" variants, which die on the 'nurse' exclude before
    # the location screen ever runs.
    RemoteTitlePatterns = @(
        '\bremote\b','work from home','\bwfh\b','home[- ]based','telecommut'
    )

    # ---- DEVELOPER-IN-DISGUISE SCREEN, added 2026-09-10.
    #
    # Two leads in a fortnight carried a systems title over a software-engineering
    # job: a startup's "Junior Systems Administrator" (Python and C++) and a
    # university's "Senior Systems Engineer". TitleExclude cannot catch these --
    # the title is one the include list actively wants -- so the posting TEXT has to.
    #
    # Scored, not absolute. A sysadmin posting legitimately mentions scripting and
    # code review; a developer posting stacks several of these. Two or more distinct
    # signals raises a CHECK, and the matched signals are named in the reason so you
    # can judge rather than trust a verdict.
    # IT-context test for the compliance title family, added 2026-09-30.
    # 'compliance analyst', 'controls analyst' and '\bgrc\b' in TitleInclude ran
    # 2-for-2 noise -- financial and regulatory compliance reqs, not IT compliance.
    # Rather than drop the keywords (which would bin the genuine hits), the title
    # keeps the posting alive and the DESCRIPTION has to earn it. Gate runs in the
    # post-detail re-screen loop, same place as Test-PhysicalDemand.
    ItContextSignals = @(
        'information (technology|security|systems)', '\bIT\b', '\bICT\b',
        'cyber', 'infosec', 'information assurance',
        'NIST', '800-171', '800-53', '\bCMMC\b', 'ISO 27001', 'SOC 2', '\bFedRAMP\b',
        'HIPAA Security Rule', '\bCJIS\b', '\bITAR\b', '\bPCI[ -]?DSS\b',
        'access (control|review|certification)', 'identity', 'least privilege',
        'vulnerabilit', 'patch', 'endpoint', 'encryption', 'SIEM',
        'Active Directory', '\bEntra\b', 'Azure', 'Microsoft 365', '\bM365\b',
        'system(s)? (hardening|baseline|configuration)',
        'audit (log|trail|evidence)', 'control (owner|evidence|testing|mapping)',
        'security (control|posture|framework|policy|awareness)'
    )

    DeveloperSignals = [ordered]@{
        'software development lifecycle' = '(?i)software development life\s?cycle|\bSDLC\b'
        'writes production code'         = '(?i)(writ\w+|develop\w+|ship\w+)[^.]{0,30}production[- ]?(code|software|services)'
        'designs and builds software'    = '(?i)design\w*\s+and\s+(develop|implement|build)\w*\s+(software|applications|services|features)'
        # NO TRAILING \b HERE. '+' and '#' are non-word characters, so \b after c\+\+
        # or c# can never match and the whole branch would be dead -- found by test
        # on 2026-09-10, which is exactly the silent-rule failure this suite is for.
        'compiled-language proficiency'  = '(?i)proficien\w+[^.]{0,40}(\bc\+\+|\bjava\b|\bgolang\b|\bgo\b|\brust\b|\bscala\b|\bkotlin\b|\bc#)'
        'years of software engineering'  = '(?i)\d\+?\s*years?[^.]{0,40}software\s+(development|engineering)'
        'source control workflow'        = '(?i)\bpull requests?\b|\bcode reviews?\b|\bmerge requests?\b'
        'test-driven development'        = '(?i)\bunit tests?\b|test[- ]driven|\bTDD\b'
        'front or back end'              = '(?i)\bfull[- ]stack\b|\bfront[- ]end\b|\bback[- ]end\b'
        'builds APIs'                    = '(?i)(design|develop|build|implement)\w*[^.]{0,25}\b(rest|graphql)\b[^.]{0,15}api'
        'computer science degree'        = '(?i)degree in computer science'
    }

    # ---- REMOTE VETTING, added 2026-09-10.
    #
    # Remote reqs fail in ways an onsite req does not, and the location string never
    # says so -- it has to come out of the posting text.

    # ABSOLUTE. A remote role that will not hire in your state is not a lead, in the
    # same class as the driver's-licence requirement.
    RemoteFlag = [ordered]@{
        'CHECK: Eastern-hours coverage stated -- confirm the start time in your time zone' =
            @('\beastern (?:time|standard time|daylight time)\b','\bET\s+hours\b','\bEST\b','\bEDT\b','east coast hours')
        'CHECK: remote in name only -- requires living near an office' =
            @('within\s+commuting\s+distance','must\s+resid[e]?\s+(?:in|within|near)','commutable\s+distance',
              'hybrid[^.]{0,40}\d\s*days?\s*(?:per|a)\s*week','required\s+to\s+be\s+onsite')
        'CHECK: relocation expected' = @('relocat(?:e|ion)\s+(?:is\s+)?(?:required|expected)')
        'CHECK: travel requirement stated' = @('travel[^.]{0,30}\d{2}\s*%','up\s+to\s+\d{2}\s*%\s+travel')
    }

    # ---- GEOGRAPHY THAT CANNOT BE DECIDED FROM THE STRING ----
    #
    # Both default to empty, which reproduces the behaviour of a profile that
    # does not set them: nothing is flagged. Your LOCAL profile populates them.
    # They live in the defaults so every lookup below is safe under StrictMode
    # whatever a profile omits.

    # Cities that are only PARTLY in scope. A posting carries a city and never a
    # street address, so these cannot be screened either way -- they are flagged.
    # Renamed on 2026-10-12: the old name described a REGION while the values
    # were CITIES and the question asked was a street address.
    WorksiteCheck     = @()
    WorksiteCheckNote = ''

    # Phrases that name a REGION rather than a city -- "Greater <City> Area",
    # "<Bay> Region". No city-level rule can judge these, in either direction.
    RegionCheck       = @()
    RegionCheckNote   = ''

    # ---- OPTIONAL SCREENS, added 2026-12-27 (2.0.0) ----
    #
    # A profile that left one of these out passed the startup check and then
    # stopped the run at the first posting, after reading every board. Empty
    # means that screen is off.
    TitleProtect      = @()
    LocationExclude   = @()
    CommuteExclude    = @()
    RemoteBlock       = @()

}

function Merge-JobSweepProfile {
    <# Overlays profile data files onto the built-in defaults and returns the
       merged config.

       REPLACE-BY-KEY, not deep-merge: a key present in a profile replaces the
       default wholesale, so a list can be SHORTENED as well as extended. Files
       apply in order, so a later one wins.

       Import-PowerShellDataFile parses data only and will not execute code in a
       profile, which is the point. Note that it REJECTS [ordered]@{}, so any key
       whose order is semantic has to stay in the defaults above -- RemoteFlag and
       DeveloperSignals both do. #>
    param(
        [Parameter(Mandatory)][hashtable] $Defaults,
        [Parameter(Mandatory)][string[]]  $ProfilePath,
        [string[]] $RequireKeys = @('TitleInclude','TitleExclude','LocationInclude','Sources'),

        # Keys a profile may set that have NO entry in the defaults above. Every
        # other valid key is a default key. Adding a profile setting means adding
        # it here or to the defaults -- see the unknown-key check below for why.
        [string[]] $KnownKeys = @(
            'TitleInclude','TitleProtect','TitleExclude',
            'LocationExclude','CommuteExclude','LocationInclude',
            'RemoteBlock','LiftingLimitLb','PayFloor','TravelMax','ClearanceScreen','DegreeScreen','Sources','OutputRoot',
            'Discovery'
        )
    )

    $merged = @{}
    foreach ($k in $Defaults.Keys) { $merged[$k] = $Defaults[$k] }

    $validKeys = @($Defaults.Keys) + $KnownKeys

    foreach ($path in $ProfilePath) {
        if (-not (Test-Path -LiteralPath $path)) { throw "Profile not found: $path" }
        $data = Import-PowerShellDataFile -LiteralPath $path

        # A RENAME MUST NOT SILENTLY DISABLE A FILTER. Added 2026-10-12.
        #
        # Merging is replace-by-key, so an unrecognised key was simply carried into
        # $Config and never read. Rename a key in this script, forget the profile,
        # and the filter stops firing with no error anywhere -- the screening just
        # quietly gets weaker. That is the same silent-wrong-answer shape as an
        # empty TitleInclude, and it is cheap to close: anything not in the schema
        # is a typo or a stale name, and both deserve to stop the run.
        $unknown = @($data.Keys | Where-Object { $_ -notin $validKeys })
        if ($unknown.Count -gt 0) {
            throw ("Profile '{0}' has unrecognised key(s): {1}.`n  Valid keys: {2}" -f `
                   $path, ($unknown -join ', '), (($validKeys | Sort-Object -Unique) -join ', '))
        }

        foreach ($k in $data.Keys) { $merged[$k] = $data[$k] }
    }

    # FAIL LOUDLY, NEVER QUIETLY. Without this, a profile that did not load leaves
    # TitleInclude empty, Test-TitleMatch then matches nothing, and the run reports
    # zero candidates and a normal-looking quiet day. That is a silent wrong answer,
    # which is the worst failure class this toolset has shipped.
    # A misspelt mode would otherwise fall through to the default with no word said.
    foreach ($modeKey in @('ClearanceScreen', 'DegreeScreen')) {
        if ($merged.ContainsKey($modeKey) -and $merged[$modeKey] -notin @('drop', 'check', 'off')) {
            throw ("{0} must be 'drop', 'check' or 'off', not '{1}'. Checked: {2}" -f `
                   $modeKey, $merged[$modeKey], ($ProfilePath -join ', '))
        }
    }

    $missing = @($RequireKeys | Where-Object {
        -not $merged.ContainsKey($_) -or @($merged[$_]).Count -eq 0 })
    if ($missing.Count -gt 0) {
        throw ("Profile incomplete -- missing or empty: {0}. Checked: {1}" -f `
               ($missing -join ', '), ($ProfilePath -join ', '))
    }

    $merged
}

function Get-JobSweepHome {
    <# The folder that holds your profile and your sweeps. In a clone or a download
       it is the scripts' own folder. Installed as a module, the scripts sit in a
       folder that each update replaces, so it is Documents\JobSweep instead, or the
       folder named in the JOBSWEEP_HOME environment variable. The module manifest
       beside the scripts is what tells the two apart. #>
    param([Parameter(Mandatory)][string]$ScriptRoot)
    if (-not (Test-Path -LiteralPath (Join-Path $ScriptRoot 'JobSweep.psd1') -PathType Leaf)) { return $ScriptRoot }
    if ($env:JOBSWEEP_HOME) {
        if (-not [IO.Path]::IsPathRooted($env:JOBSWEEP_HOME)) { throw "JOBSWEEP_HOME must be a full path, not '$($env:JOBSWEEP_HOME)'." }
        return $env:JOBSWEEP_HOME
    }
    $documents = [Environment]::GetFolderPath('MyDocuments')
    if (-not $documents) { throw 'This account has no Documents folder. Set the JOBSWEEP_HOME environment variable to the folder JobSweep should use.' }
    return (Join-Path $documents 'JobSweep')
}

function Get-JobSweepProfilePath {
    <# The title rules and the local profile to use when -ProfilePath isn't given.
       Your own copy of the title rules wins over the ones that ship. With
       -AllowExample a missing local profile falls back to the shipped example. #>
    param(
        [Parameter(Mandatory)][string] $ScriptRoot,
        [Parameter(Mandatory)][string] $HomePath,
        [switch] $AllowExample
    )
    $titles = Join-Path $HomePath 'JobSweep.targeting.psd1'
    if (-not (Test-Path -LiteralPath $titles)) { $titles = Join-Path $ScriptRoot 'JobSweep.targeting.psd1' }
    $local = Join-Path $HomePath 'JobSweep.local.psd1'
    if (-not (Test-Path -LiteralPath $local)) {
        if (-not $AllowExample) { throw "There is no profile yet: $local. Run Initialize-JobSweep to create it, then fill it in." }
        $local = Join-Path $ScriptRoot 'JobSweep.local.example.psd1'
    }
    return @($titles, $local)
}

# ============================================================================
#  LOGGING AND RETRY
# ============================================================================

# Write-Log and the startup helpers are defined BEFORE the profiles load. The trap
# in MAIN covers the whole script, and when it fired on a profile error with
# Write-Log not yet defined, all anyone saw was "Write-Log is not recognized" --
# the real error, a missing profile or an unknown key, was swallowed. Fixed 2026-10-20.
function Write-Log {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
        Justification = 'False positive: no Write-Log cmdlet exists in Windows PowerShell 5.1 or PowerShell 7.')]
    param(
        [Parameter(Mandatory)][string] $Message,
        [ValidateSet('INFO','OK','WARN','ERROR','STEP')][string] $Level = 'INFO'
    )
    $stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $line  = "$stamp  [$($Level.PadRight(5))] $Message"
    if ($script:LogFile) {
        try { Add-Content -Path $script:LogFile -Value $line -Encoding UTF8 -ErrorAction Stop }
        catch { Write-Verbose "log write skipped: $($_.Exception.Message)" }   # never let logging break the run
    }
    switch ($Level) {
        'ERROR' { $script:RunErrors++;   Write-Host $Message -ForegroundColor Red }
        'WARN'  { $script:RunWarnings++; Write-Host $Message -ForegroundColor Yellow }
        'OK'    { Write-Host $Message -ForegroundColor Green }
        'STEP'  { Write-Host $Message -ForegroundColor Cyan }
        default { Write-Host $Message -ForegroundColor DarkGray }
    }
}

function Open-FallbackLog {
    <# Before the output root is known there is no Sweeps\logs, so a run that dies
       at startup logs beside your profile instead, or in the temp folder when that
       folder isn't there. There is still a record of why. #>
    param([string] $Stamp, [string] $Folder)
    $fallbackDir = if ($Folder -and (Test-Path -LiteralPath $Folder -PathType Container)) { Join-Path $Folder 'logs' }
                   else { Join-Path ([IO.Path]::GetTempPath()) 'JobSweep-logs' }
    try {
        if (-not (Test-Path $fallbackDir)) { New-Item -ItemType Directory -Path $fallbackDir -Force | Out-Null }
        $script:LogFile = Join-Path $fallbackDir ("sweep-{0}.log" -f $Stamp)
    } catch { Write-Verbose "fallback log unavailable, console only: $($_.Exception.Message)" }
}

function Complete-RunEarly {
    Write-Log ('-' * 62)
    Write-Log 'Aborted during startup. Exit code 2.' 'ERROR'
}

$logStamp = Get-Date -Format 'yyyy-MM-dd-HHmmss'

# Profiles live beside this script, or in Documents\JobSweep for the module,
# unless -ProfilePath says otherwise.
$sweepHome = $null
try {
    $sweepHome = Get-JobSweepHome $PSScriptRoot
    if (-not $ProfilePath) { $ProfilePath = @(Get-JobSweepProfilePath -ScriptRoot $PSScriptRoot -HomePath $sweepHome) }
    $Config = Merge-JobSweepProfile -Defaults $Config -ProfilePath $ProfilePath

    # Where you keep your sweeps is personal, so it lives in the LOCAL profile, not
    # here. A .psd1 cannot read $env:, so %VAR% references in the profile value are
    # expanded. With neither set, output lands beside the profile. In a clone that is
    # this folder, where Sweeps\ is gitignored.
    if (-not $PSBoundParameters.ContainsKey('OutputRoot')) {
        $OutputRoot = if ($Config.ContainsKey('OutputRoot') -and $Config.OutputRoot) {
            [Environment]::ExpandEnvironmentVariables([string]$Config.OutputRoot)
        } else {
            $sweepHome
        }
    }
} catch {
    Open-FallbackLog $logStamp $sweepHome
    Write-Log ('=' * 62)
    Write-Log "Profile failed to load: $($_.Exception.Message)" 'ERROR'
    if ($ProfilePath) { Write-Log "Profiles: $($ProfilePath -join ', ')" 'ERROR' }
    Complete-RunEarly
    exit 2
}

function ConvertFrom-RetryAfter {
    <# Retry-After is either delta-seconds ("120") or an HTTP-date. The old code cast
       straight to [int], so a date threw, was swallowed, and the wait fell back to the
       short default. Returns whole seconds, 0 when unreadable or already past. #>
    param([string]$Value, [datetime]$Now = [datetime]::UtcNow)
    if ([string]::IsNullOrWhiteSpace($Value)) { return 0 }
    $v = $Value.Trim()
    $n = 0
    if ([int]::TryParse($v, [ref]$n)) { return [math]::Max(0, $n) }
    $d = [datetimeoffset]::MinValue
    if ([datetimeoffset]::TryParse($v, [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$d)) {
        return [int][math]::Max(0, [math]::Ceiling(($d.UtcDateTime - $Now).TotalSeconds))
    }
    return 0
}

function Get-RetryWait {
    <# Seconds to wait before the next attempt. Retry-After wins when sent (capped at
       five minutes). A 429 without one backs off far longer than a 5xx: 15, 30, 60, 60.
       The old 2, 4, 8, 16 gave a rate-limited endpoint about 30 s in all, and the
       Microsoft search was still throttling at the end of it, so whole queries were
       lost (5 Nov and 9 Nov 2026). #>
    param([int]$Status, [int]$RetryAfter, [int]$Attempt)
    if ($RetryAfter -gt 0) { return [math]::Min(300, $RetryAfter) }
    if ($Status -eq 429)   { return [int][math]::Min(60, 15 * [math]::Pow(2, $Attempt - 1)) }
    return [int][math]::Min(120, [math]::Pow(2, $Attempt))
}

function Get-HttpFailure {
    <# Pulls status code and Retry-After out of a terminating web error on both
       PowerShell 5.1 (HttpWebResponse) and 7+ (HttpResponseMessage). #>
    param($ErrorRecord)
    $result = [pscustomobject]@{ Status = 0; RetryAfter = 0 }
    try {
        $resp = $ErrorRecord.Exception.Response
        if (-not $resp) { return $result }

        try { $result.Status = [int]$resp.StatusCode } catch { Write-Verbose "no HTTP status on the error: $($_.Exception.Message)" }

        # PS 7 / .NET: Headers is a collection of KeyValuePair
        try {
            $ra = $resp.Headers | Where-Object { $_.Key -eq 'Retry-After' } | Select-Object -First 1
            if ($ra) { $result.RetryAfter = ConvertFrom-RetryAfter ([string]($ra.Value | Select-Object -First 1)) }
        } catch { Write-Verbose "Retry-After not readable as PS 7 headers: $($_.Exception.Message)" }
        # PS 5.1 / WebResponse: Headers is a NameValueCollection
        if ($result.RetryAfter -eq 0) {
            try {
                $v = $resp.Headers['Retry-After']
                if ($v) { $result.RetryAfter = ConvertFrom-RetryAfter ([string]$v) }
            } catch { Write-Verbose "Retry-After not readable as PS 5.1 headers: $($_.Exception.Message)" }
        }
    } catch { Write-Verbose "HTTP failure details unavailable: $($_.Exception.Message)" }
    return $result
}

function Test-HttpNotFound {
    <# True when a web error is a 404. The status comes from the response where
       there is one; the message is the fallback ("404 (Not Found)" on 7,
       "(404) Not Found" on 5.1). #>
    param($ErrorRecord)
    if ((Get-HttpFailure $ErrorRecord).Status -eq 404) { return $true }
    return ([string]$ErrorRecord.Exception.Message -match '\b404\b')
}

function Get-GiveUpLevel {
    <# How a request that ran out of retries is logged. A Microsoft query that
       gives up in the first pass is queued and read again at the end of the run,
       so its give-up is a WARN. It is an ERROR only when nothing will retry it.
       Before 1.8.3 every give-up was an ERROR, so a run whose retry pass
       recovered everything still reported errors and read as incomplete. #>
    param([bool]$RetryLater)
    if ($RetryLater) { return 'WARN' }
    return 'ERROR'
}

# ---- Sites with no address (2.0.1) -------------------------------------------
# When a job system is down, the names of all its sites can stop having an address.
# Retrying each employer in full then takes about 40 seconds apiece: on 27 Dec 2026 an
# iCIMS outage held up a sweep of 19 employers for 13.5 minutes. So the sites that ran
# out of retries this way are remembered by domain. Any other site is still tried once,
# and the first that answers puts its domain back to normal. One iCIMS site kept its
# address in that outage and never replied, so no reply at all counts here too.
$script:NameFailures = @{}

function Test-NameFailure {
    <# True when a web error means the site's name has no address. 5.1 says so in the
       WebException's status, 7 in the socket error inside it. Pure. #>
    param($ErrorRecord)
    $e = $ErrorRecord.Exception
    while ($e) {
        if ($e -is [System.Net.WebException] -and $e.Status -eq [System.Net.WebExceptionStatus]::NameResolutionFailure) { return $true }
        if ($e -is [System.Net.Sockets.SocketException] -and "$($e.SocketErrorCode)" -in 'HostNotFound', 'NoData', 'TryAgain') { return $true }
        $e = $e.InnerException
    }
    return $false
}

function Get-SiteDomain {
    <# "icims.com" for https://careers-acme.icims.com/jobs, and "acme.co.uk" for
       https://jobs.acme.co.uk/. '' when there is no host to read. Pure. #>
    param([string]$Uri)
    $u = $null
    if (-not [uri]::TryCreate($Uri, [UriKind]::Absolute, [ref]$u) -or -not $u.Host) { return '' }
    $p = @($u.Host.ToLowerInvariant() -split '\.')
    $keep = if ($p.Count -gt 2 -and $p[-1].Length -eq 2 -and $p[-2].Length -le 3) { 3 } else { 2 }
    return (@($p | Select-Object -Last $keep) -join '.')
}

function Get-NameFailureLimit {
    <# How many attempts a site that gives no reply gets: one when it has already run
       out of retries for want of an address, or when two on its domain have. #>
    param([string]$Uri, [int]$MaxAttempts)
    $domain = Get-SiteDomain $Uri
    if (-not $domain -or -not $script:NameFailures.ContainsKey($domain)) { return $MaxAttempts }
    $sites = $script:NameFailures[$domain]
    if ($sites.Count -ge 2 -or $sites.ContainsKey(([uri]$Uri).Host)) { return 1 }
    return $MaxAttempts
}

function Add-NameFailure {
    <# Remembers a site that ran out of retries because its name has no address. #>
    param([string]$Uri)
    $domain = Get-SiteDomain $Uri
    if (-not $domain) { return }
    if (-not $script:NameFailures.ContainsKey($domain)) { $script:NameFailures[$domain] = @{} }
    $sites = $script:NameFailures[$domain]
    $before = $sites.Count
    $sites[([uri]$Uri).Host] = $true
    if ($before -eq 1 -and $sites.Count -eq 2) {
        Write-Log "  Two $domain sites have no address, so it is probably down. Its other sites are tried once each." 'WARN'
    }
}

function Invoke-WithRetry {
    <# Retries 429 / 408 / 5xx and bare network faults with exponential backoff,
       honouring Retry-After when the server sends one. Anything else rethrows. #>
    param(
        [Parameter(Mandatory)][scriptblock] $Action,
        [string] $Label = 'request',
        [string] $Uri
    )
    $attempt = 0
    while ($true) {
        $attempt++
        try {
            & $Action
            if ($script:NameFailures.Count) { $script:NameFailures.Remove((Get-SiteDomain $Uri)) }
            return
        } catch {
            $f = Get-HttpFailure $_
            $noAddress = Test-NameFailure $_
            $limit = if ($f.Status -eq 0) { Get-NameFailureLimit -Uri $Uri -MaxAttempts $MaxAttempts } else { $MaxAttempts }
            $transient = ($f.Status -eq 429 -or $f.Status -eq 408 -or $f.Status -eq 0 -or
                          ($f.Status -ge 500 -and $f.Status -le 599))
            if (-not $transient -or $attempt -ge $limit) {
                if ($noAddress) { Add-NameFailure $Uri }
                if ($f.Status -eq 429) {
                    $later = if ($script:RetryLater) { ' -- will be retried later in the run' } else { '' }
                    Write-Log "$Label : rate limited (429) and out of retries after $attempt attempts$later" (Get-GiveUpLevel $script:RetryLater)
                }
                throw
            }
            $wait = Get-RetryWait -Status $f.Status -RetryAfter $f.RetryAfter -Attempt $attempt
            $what = if ($f.Status -gt 0) { "HTTP $($f.Status)" } else { 'network fault' }
            Write-Log "$Label : $what on attempt $attempt of $MaxAttempts -- waiting $wait s" 'WARN'
            Start-Sleep -Seconds $wait
        }
    }
}

# ============================================================================
#  HELPERS
# ============================================================================

function Convert-HtmlToText {
    param([string]$Html)
    if ([string]::IsNullOrWhiteSpace($Html)) { return '' }
    $t = $Html
    $t = [regex]::Replace($t, '(?is)<(script|style).*?</\1>', ' ')
    $t = [regex]::Replace($t, '(?i)<br\s*/?>|</p>|</li>|</div>|</tr>', "`n")
    $t = [regex]::Replace($t, '(?s)<[^>]+>', ' ')
    $t = [System.Net.WebUtility]::HtmlDecode($t)
    $t = [regex]::Replace($t, '[ \t\r\f\v]+', ' ')
    $t = [regex]::Replace($t, ' ?\n ?', "`n")
    $t = [regex]::Replace($t, '\n{3,}', "`n`n")
    return $t.Trim()
}

function Get-WebTimeoutParameter {
    <# Timeouts for the web cmdlets. On PowerShell 7.4 and later -TimeoutSec is only
       an alias of -ConnectionTimeoutSeconds: it limits the connect, and a response
       body that stops arriving is read for ever unless -OperationTimeoutSeconds is
       set as well. That is the likely cause of the 107-minute stall on one Workday
       board on 11 Nov 2026, with no retry logged. Windows PowerShell 5.1 has no
       such parameter, and its -TimeoutSec already covers the whole request. #>
    param([bool]$HasOperationTimeout, [int]$Seconds = 45)
    $p = @{ TimeoutSec = $Seconds }
    if ($HasOperationTimeout) { $p['OperationTimeoutSeconds'] = $Seconds }
    return $p
}
$script:WebTimeout = Get-WebTimeoutParameter -HasOperationTimeout (
    (Get-Command Invoke-WebRequest).Parameters.ContainsKey('OperationTimeoutSeconds'))

function Invoke-Json {
    <# -Headers and -WebSession were added for Dayforce, which wants a CSRF token
       in a header and the cookie that came with it. Both are optional, so every
       other provider calls this exactly as before.
       The reply's bytes are read as UTF-8, which JSON always is (1.23.5). Many
       boards name no charset, and Windows PowerShell 5.1 then takes the text as
       Latin-1. A reply that is not JSON comes back as its text. #>
    param([string]$Uri, [string]$Method = 'Get', $Body, [string]$Label,
          [hashtable]$Headers, [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession)
    if (-not $Label) { $Label = ($Uri -split '\?')[0] }
    $p = @{ Uri = $Uri; Method = $Method; UserAgent = $UserAgent }
    foreach ($k in $script:WebTimeout.Keys) { $p[$k] = $script:WebTimeout[$k] }
    if ($null -ne $Body) {
        $p['Body']        = ($Body | ConvertTo-Json -Depth 6 -Compress)
        $p['ContentType'] = 'application/json'
    }
    if ($Headers)    { $p['Headers']    = $Headers }
    if ($WebSession) { $p['WebSession'] = $WebSession }
    $r = Invoke-WithRetry -Label $Label -Uri $Uri -Action { Invoke-WebRequest -UseBasicParsing @p }
    $text = [Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()).TrimStart([char]0xFEFF)
    try { return ($text | ConvertFrom-Json) }
    catch { Write-Verbose "$Label : the reply is not JSON: $($_.Exception.Message)"; return $text }
}

function Invoke-Utf8Json {
    <# A JSON reply read as UTF-8 whatever its header says. Oracle names no charset,
       and Windows PowerShell 5.1 then takes the text as Latin-1, so an accented
       letter in a title or place arrives as two wrong ones (1.21.0). Reading the
       bytes gives both editions the same text. #>
    param([string]$Uri)
    $t = $script:WebTimeout
    $r = Invoke-WithRetry -Label (($Uri -split '\?')[0]) -Uri $Uri -Action {
        Invoke-WebRequest -Uri $Uri -UserAgent $UserAgent -UseBasicParsing @t
    }
    return (Repair-EightfoldJson ([Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray())) | ConvertFrom-Json)
}

function Invoke-Html {
    param([string]$Uri)
    $t = $script:WebTimeout
    return (Invoke-WithRetry -Label (($Uri -split '\?')[0]) -Uri $Uri -Action {
        Invoke-WebRequest -Uri $Uri -UserAgent $UserAgent -UseBasicParsing @t
    }).Content
}

function Get-DegreeFlag {
    <# Returns: none | equivalency | hard | unknown #>
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return 'unknown' }
    # 'BS or BA' / 'B.S. or B.A.' and 'BS degree' added 2026-11-30 (1.16.1): a
    # posting saying only "BS or BA Degree and/or equivalent working experience"
    # read as 'none'.
    $deg = '(?i)(bachelor|b\.?s\.?/b\.?a\.?|\bBA/BS\b|\bBS/BA\b|four[- ]year degree|undergraduate degree|' +
           '\bB\.?[AS]\.?\s+(or|and)\s+B\.?[AS]\.?(?![A-Za-z])|\bB\.?[AS]\.?\s+degree)'
    if ($Text -notmatch $deg) { return 'none' }
    $equiv = '(?i)(or equivalent|equivalent (work )?experience|equivalent combination|' +
             'in lieu of|may be substituted|or a combination of education)'
    if ($Text -match $equiv) { return 'equivalency' }
    return 'hard'
}

function Get-DegreeScreen {
    <# What a posting's degree flag (from Get-DegreeFlag) does to it. Added
       2026-11-23 (1.15.0): two hard-degree reqs a week were reaching the board
       with only a CHECK note.

       Whether a degree with no equivalency clause is a deal-breaker is personal,
       so the profile decides with DegreeScreen:
         'drop'  -- the posting is screened out (it stays in screened.csv)
         'check' -- it is kept with a CHECK note (the default, and the only
                    behaviour before 1.15.0)
         'off'   -- no note at all
       Only 'hard' is acted on. 'equivalency', 'none' and 'unknown' (no text to
       read) are never dropped. Returns 'out', 'check' or 'none'. #>
    param([string]$Degree, [string]$Mode = '')
    # Resolved here, not in a param default -- see Test-PhysicalDemand.
    if (-not $Mode) {
        $Mode = if ($Config -and $Config.ContainsKey('DegreeScreen') -and $Config.DegreeScreen) {
                    [string]$Config.DegreeScreen } else { 'check' }
    }
    if ($Degree -ne 'hard' -or $Mode -eq 'off') { return 'none' }
    if ($Mode -eq 'drop') { return 'out' }
    return 'check'
}

function Test-LicenceRequired {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $false }
    return ($Text -match "(?i)(driver'?s?\s+licen[sc]e|valid\s+licen[sc]e\s+to\s+drive|driving\s+record|driving\s+history|reliable\s+transportation)")
}

function Test-ClearanceRequired {
    <# Screens postings that need a Secret, Top Secret or TS/SCI clearance. Added
       2026-11-03 (1.5.0), after a Dayforce board with hundreds of cleared roles.

       Whether a clearance requirement is a deal-breaker is personal, so the
       profile decides with ClearanceScreen:
         'drop'  -- a posting that REQUIRES one is screened out
         'check' -- it is kept with a CHECK note (the default)
         'off'   -- no screening
       A posting that offers a PATH to a clearance ("ability to obtain", "must
       obtain within 90 days", "will sponsor") or only prefers one is never
       dropped: it gets a CHECK note whatever the setting, because that is a door,
       not a wall.

       Read sentence by sentence. "Secret" and "Top Secret" count only beside the
       word clearance (or clearable, polygraph), so "trade secrets" is not a hit;
       TS/SCI counts on its own. A sentence that says no clearance is needed is
       ignored. Returns objects with Level 'out' or 'check' and a Why. #>
    param([string]$Text, [string]$Mode = '')
    $hits = @()
    if ([string]::IsNullOrWhiteSpace($Text)) { return $hits }

    # Resolved here, not in a param default -- see Test-PhysicalDemand.
    if (-not $Mode) {
        $Mode = if ($Config -and $Config.ContainsKey('ClearanceScreen') -and $Config.ClearanceScreen) {
                    [string]$Config.ClearanceScreen } else { 'check' }
    }
    if ($Mode -eq 'off') { return $hits }

    $tsSci   = '(?i)\bts\s*/\s*sci\b|\bts-sci\b|\btop\s+secret\s*/\s*sci\b'
    $level   = '(?i)\b(top\s+secret|secret)\b'
    $context = '(?i)clearanc|clearable|polygraph|\bpoly\b|security\s+investigation'
    $negated = '(?i)\b(no|not|without)\b[^.]{0,30}\bclearance\b[^.]{0,20}\b(required|needed|necessary)\b|\bdoes\s+not\s+require\b[^.]{0,30}clearance'
    $path    = '(?i)\b(ability|able)\s+to\s+(obtain|acquire|get|be\s+granted)|\beligib\w*\s+(to\s+obtain|for)\b|' +
               '\b(must|will|required\s+to)\s+(obtain|acquire)\b|\bwilling(ness)?\s+to\s+(obtain|undergo|apply)|' +
               '\bsponsor|\bobtainable\b|\bclearable\b|\b(within|in)\s+\d+\s+(days|months)\b'
    $pref    = '(?i)\b(preferred|a\s+plus|desired|desirable|nice\s+to\s+have|bonus|advantageous)\b'
    $must    = '(?i)\bmust\b|\brequired\b(?!\s+to\s+obtain)'
    # Holding one already: "active Secret", "must hold a TS/SCI". It outranks a path
    # in the same sentence ("active Secret and the ability to obtain TS/SCI") unless
    # the path is offered as the alternative ("active Secret, or the ability to obtain").
    $hold    = '(?i)\b(active|current|existing)\b|\b(must|should)\s+(have|hold|possess)\b'
    $orPath  = '(?i)\bor\b[^.]{0,40}\b(ability|able|eligib)'

    $required = @(); $soft = @()
    foreach ($s in ($Text -split '(?<=[.!?;])\s+|\r?\n')) {
        if ([string]::IsNullOrWhiteSpace($s)) { continue }
        $name = ''
        if ($s -match $tsSci) { $name = 'TS/SCI' }
        elseif ($s -match $context -and $s -match $level) {
            $name = if ($Matches[1] -match '(?i)top') { 'Top Secret' } else { 'Secret' }
        }
        if (-not $name -or $s -match $negated) { continue }
        if ($s -match $pref -and $s -notmatch $must)                     { $soft += "$name preferred, not required" }
        elseif ($s -match $hold -and -not ($s -match $path -and $s -match $orPath)) { $required += $name }
        elseif ($s -match $path)                                         { $soft += "$name, with a path to obtain it" }
        else                                                             { $required += $name }
    }

    if ($required.Count -gt 0) {
        $what = (@($required | Select-Object -Unique) -join ', ')
        $lvl  = if ($Mode -eq 'drop') { 'out' } else { 'check' }
        $hits += [pscustomobject]@{ Level = $lvl; Why = "requires an active $what clearance" }
    } elseif ($soft.Count -gt 0) {
        $hits += [pscustomobject]@{ Level = 'check'; Why = (@($soft | Select-Object -Unique) -join '; ') }
    }
    return $hits
}

function Get-AnnualPayTop {
    <# The top of a Pay range (as Get-PayRange writes it) as a yearly figure, or 0
       when it cannot be told. Added 2026-12-15 (1.18.0) for PayFloor.

       The highest number in the range is the top ("$70k" is 70,000). An hourly
       figure is worked out at 2,080 hours, weekly at 52 and monthly at 12. With
       no unit, a top under 300 is read as hourly and one of 20,000 or more as
       yearly; anything between (a monthly salary looks like $8,500-$11,800) is
       left undecided (0) rather than guessed. Every number counts, so the top of
       "$62,000-71,000" is 71,000 although it has no dollar sign. #>
    param([string]$Pay)
    if ([string]::IsNullOrWhiteSpace($Pay)) { return 0 }
    $nums = @([regex]::Matches($Pay, '(?i)(\d[\d,]*(?:\.\d+)?)\s*(k\b)?') | ForEach-Object {
        $n = [double]::Parse(($_.Groups[1].Value -replace ',', ''), [Globalization.CultureInfo]::InvariantCulture)
        if ($_.Groups[2].Success) { $n * 1000 } else { $n }
    })
    if ($nums.Count -eq 0) { return 0 }
    $top = ($nums | Measure-Object -Maximum).Maximum
    if ($Pay -match '(?i)/\s*hr\b|\bper\s+hour\b|\ban\s+hour\b|\bhourly\b|/\s*hour\b') { return $top * 2080 }
    if ($Pay -match '(?i)\bper\s+week\b|\bweekly\b|/\s*w(ee)?k\b') { return $top * 52 }
    if ($Pay -match '(?i)\bper\s+month\b|\bmonthly\b|/\s*mo(nth)?\b') { return $top * 12 }
    if ($Pay -match '(?i)\bper\s+(year|annum)\b|\bannual(ly)?\b|\byearly\b|/\s*yr\b|/\s*year\b') { return $top }
    if ($top -lt 300) { return $top * 2080 }
    if ($top -ge 20000) { return $top }
    return 0
}

function Test-PayFloor {
    <# The reason a posting's stated pay tops out below PayFloor (a yearly figure
       in your local profile), or '' when it does not, the pay is not stated, or
       PayFloor is not set. Added 2026-12-15 (1.18.0) after an hourly posting
       far under the maintainer's floor reached the candidates. Only the TOP of the range counts, so a
       wide band that reaches the floor is kept. #>
    param([string]$Pay, [double]$Floor = 0)
    if ($Floor -le 0) {
        $Floor = if ($Config -and $Config.ContainsKey('PayFloor') -and [double]$Config.PayFloor -gt 0) { [double]$Config.PayFloor } else { 0 }
    }
    if ($Floor -le 0) { return '' }
    $top = Get-AnnualPayTop $Pay
    if ($top -le 0 -or $top -ge $Floor) { return '' }
    $ci = [Globalization.CultureInfo]::InvariantCulture
    return ('pay tops out at about ${0} a year ({1}), floor is ${2}' -f $top.ToString('#,##0', $ci), $Pay.Trim(), $Floor.ToString('#,##0', $ci))
}

function Test-TravelLimit {
    <# The reason a posting states more travel than TravelMax (a percentage in
       your local profile), or '' when it does not, states none, or TravelMax is
       not set. Added 2026-12-15 (1.18.0) after an "up to 75% travel" posting was
       kept with only a CHECK note. The highest percentage in a travel phrase
       counts ("10-20% travel" is 20). A stated figure at or under the limit keeps
       the existing CHECK note. #>
    param([string]$Text, [int]$Max = 0)
    if ($Max -le 0) {
        $Max = if ($Config -and $Config.ContainsKey('TravelMax') -and [int]$Config.TravelMax -gt 0) { [int]$Config.TravelMax } else { 0 }
    }
    if ($Max -le 0 -or [string]::IsNullOrWhiteSpace($Text)) { return '' }
    $pct = '(\d{1,3})\s*%?\s*(?:-|\u2013|\u2014|to)?\s*(\d{1,3})?\s*%'
    $worst = 0
    foreach ($re in @("(?i)\btravel\w*\b[^.;%`r`n]{0,40}?$pct", "(?i)$pct[^.;`r`n]{0,25}?\btravel")) {
        foreach ($m in [regex]::Matches($Text, $re)) {
            foreach ($g in 1, 2) {
                if ($m.Groups[$g].Success) { $v = [int]$m.Groups[$g].Value; if ($v -le 100 -and $v -gt $worst) { $worst = $v } }
            }
        }
    }
    if ($worst -gt $Max) { return ('travel up to {0}% stated, limit is {1}%' -f $worst, $Max) }
    return ''
}

function Test-PhysicalDemand {
    <# Screens out postings whose physical requirements exceed a threshold you set.

       TWO SEPARATE GATES:
         1. a stated lifting figure above $LiftingLimitLb
         2. unambiguous physically-demanding-environment language
       A single clause can fail both -- "Ability to lift and rack equipment up to 50 lbs.
       and work in physically demanding data center environments" is the canonical case.

       WHY A STATED FIGURE MUST EXCEED THE LIMIT BEFORE IT COUNTS: accessibility boilerplate
       rides along on plenty of ordinary desk jobs ("must be able to lift up to 10 pounds",
       "lift up to 20 lbs occasionally"). Screening those out would cost real leads for
       nothing, so only a number ABOVE the limit is a hit.

       SET YOUR OWN THRESHOLD in your local profile: LiftingLimitLb = <n>. The shipped
       default is deliberately permissive, because a limit that is too HIGH over-includes
       and sends a borderline posting to you, while one that is too LOW silently bins real
       leads. Failing open is the safe direction here.

       Returns objects, not a bool, so the caller can hard-screen the unambiguous ones and
       merely CHECK-flag the phrases that are often boilerplate -- the same treatment the
       degree flag gets, and for the same reason: a wrongly screened lead costs more than
       a wrongly kept one. #>
    param([string]$Text, [int]$LiftingLimitLb = 0)
    $hits = @()
    if ([string]::IsNullOrWhiteSpace($Text)) { return $hits }

    # Resolve the threshold HERE, not in the param default. A param default that
    # reaches for $Config throws when $Config is out of scope -- and a thrown
    # default leaves the limit at 0, which screens out EVERY stated figure. That is
    # a silent wrong answer, the failure class this toolset exists to avoid. Fall
    # back to a permissive default instead, so a missing profile over-includes.
    if ($LiftingLimitLb -le 0) {
        $LiftingLimitLb =
            if ($Config -and $Config.ContainsKey('LiftingLimitLb') -and [int]$Config.LiftingLimitLb -gt 0) {
                [int]$Config.LiftingLimitLb
            } else { 50 }
    }

    foreach ($m in [regex]::Matches($Text, "(?i)\b(?:lift|carry|move|push|pull)\w*\b[^.;`r`n]{0,60}?(\d{2,3})\s*\+?\s*(?:lbs?\b|pounds?\b)")) {
        $w = 0
        if ([int]::TryParse($m.Groups[1].Value, [ref]$w) -and $w -gt $LiftingLimitLb) {
            $hits += [pscustomobject]@{ Level='out'; Why=("lifting {0} lb stated, limit is {1}" -f $w, $LiftingLimitLb) }
        }
    }
    # Unambiguous environment language -- these are not ADA boilerplate.
    foreach ($p in @('physically demanding','physically-demanding',
                     'rack(?:ing)?\s+and\s+stack(?:ing)?','rack\s+and\s+cable')) {
        if ($Text -match "(?i)$p") { $hits += [pscustomobject]@{ Level='out'; Why=("physical environment: '{0}'" -f $Matches[0].Trim()) } }
    }
    # Often boilerplate, sometimes real. Flag, do not drop.
    foreach ($p in @('climb(?:ing)?\s+(?:a\s+)?ladders?','work(?:ing)?\s+at\s+heights',
                     'confined\s+spaces','stand(?:ing)?\s+for\s+(?:long|extended|prolonged)',
                     'on\s+your\s+feet\s+for')) {
        if ($Text -match "(?i)$p") { $hits += [pscustomobject]@{ Level='check'; Why=("possible physical demand: '{0}'" -f $Matches[0].Trim()) } }
    }
    return $hits
}

function Get-PayRange {
    <# Branches, tried in order. Widened 2026-09-20 after the Sept 18 run left the Pay
       column BLANK on two hourly rows ($34.35-$46.20/hr) while matching a monthly-salary
       band of $8,960-$12,120 fine.

       WHY IT MISSED THEM: branch 1 requires [\d,]{3,} -- three or more digit characters --
       on BOTH sides, so every hourly band under $100 fell through. $32-$46/hr, $60-70/hr
       and $34.35 to $46.20 are all two-digit figures. It only ever UNDER-reported, never
       reported a wrong number, which is why it went unnoticed for the whole search.

       WHY BRANCH 1 KEEPS ITS WIDTH REQUIREMENT: it is what stops prose matching. A posting
       that says "a $5 to $10 copay" or "$10 copays" must not produce a pay range. So the
       narrow figures are allowed ONLY in branch 2, and only when an HOURLY UNIT follows --
       the unit is mandatory there, not optional as it is in branch 1.

       Widened again 2026-11-03, after a check of every real sweep found Pay blank on 47
       postings that state pay. Same failure as before: blank, never wrong. The text is now
       decoded first, because Greenhouse hands back HTML with the dash as &mdash; between
       <span> tags. Branches 3 to 6 cover the other shapes: $70k to $150k, an hourly band
       whose unit comes BEFORE the figures, a labelled "Pay Range" with cents and no unit,
       and a minimum and a maximum on separate labelled lines. Each new narrow-figure branch
       needs a label (hourly, pay range, min/max) or cents, so copays still do not match.
       A lone figure ("$120,000+", "$5,000 sign on bonus") is still not a range. #>
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return '' }

    $Text = [System.Net.WebUtility]::HtmlDecode(($Text -replace '<[^>]+>', ' ')) -replace '\u00a0', ' '
    # iCIMS writes the currency before each figure: "USD $18.00 - USD $21.00 /Hr."
    # Others write it after: "$71,500.00 USD to $93,500.00 USD" (1.24.1).
    $dash = '(?:\s*USD)?\s*(-|\u2013|\u2014|to)\s*(USD\s*)?'

    # Each pattern is in parentheses: a comma binds tighter than +, so without them
    # 'a' + $dash + 'b', 'c' would concatenate an array.
    $patterns = @(
        # 1. salary scale: three or more digits a side, unit optional
        ('\$\s?[\d,]{3,}(\.\d{2})?' + $dash + '\$?\s?[\d,]{3,}(\.\d{2})?((?:\s*USD)?\s*(per hour|hourly|/ ?hr|annually|per year|/ ?yr))?'),
        # 2. hourly band: one to three digits a side, UNIT REQUIRED
        ('(?i)\$\s?\d{1,3}(\.\d{2})?' + $dash + '\$?\s?\d{1,3}(\.\d{2})?(?:\s*USD)?\s*(/ ?hr\b|/ ?hour\b|per hour\b|an hour\b|hourly\b)'),
        # 3. thousands written as k: $70k to $150k
        ('\$\s?\d{2,3}(\.\d)?[kK]' + $dash + '\$?\s?\d{2,3}(\.\d)?[kK]\b')
    )
    foreach ($p in $patterns) {
        $m = [regex]::Match($Text, $p)
        if ($m.Success) {
            # trailing comma: [\d,] can swallow the one after "$180,000," in running prose
            return (($m.Value -replace '\s+', ' ').Trim() -replace '[,\s]+$', '')
        }
    }

    # 4. hourly band with the unit BEFORE it: "The hourly pay range ... is from $31.10 to $44.60"
    $m = [regex]::Match($Text, '(?i)\bhourly (pay |wage |rate )?(range|rate|band)\b[^$]{0,40}(\$\s?\d{1,3}(\.\d{2})?' + $dash + '\$?\s?\d{1,3}(\.\d{2})?)')
    if ($m.Success) { return (($m.Groups[3].Value -replace '\s+', ' ').Trim() + ' per hour') }

    # 5. labelled pay range, cents, no unit: "Pay Range is $21.40-$33.80" (the unit is inferred later)
    $m = [regex]::Match($Text, '(?i)\bpay (range|rate|scale)\b[^$\d]{0,40}(\$\s?\d{1,3}\.\d{2}' + $dash + '\$?\s?\d{1,3}\.\d{2})(?!\s*(co-?pays?|deductibles?)\b)')
    if ($m.Success) { return ($m.Groups[2].Value -replace '\s+', ' ').Trim() }

    # 6. minimum and maximum on separate labelled lines (Workday "Pay Range Minimum:", iCIMS "Min / Max")
    $fig = { param($n) '\$\s?(?<' + $n + '>\d{1,3}(,\d{3})*(\.\d{2})?)\s*(?<' + $n + 'Unit>annual(ly)?\b|/ ?yr\b\.?|/ ?hr\b\.?)?' }
    $m = [regex]::Match($Text, '(?i)\bmin(imum)?\b[^$]{0,30}' + (& $fig 'lo') + '[\s\S]{0,80}?\bmax(imum)?\b[^$]{0,30}' + (& $fig 'hi'))
    if ($m.Success) {
        $unit = $m.Groups['loUnit'].Value + ' ' + $m.Groups['hiUnit'].Value
        $unit = if ($unit -match '(?i)hr') { ' per hour' } elseif ($unit -match '(?i)yr|annual') { ' per year' } else { '' }
        return ('${0} - ${1}{2}' -f $m.Groups['lo'].Value, $m.Groups['hi'].Value, $unit)
    }

    # 7 and 8, added 1.22.1: "base pay will be between $72,000 and $138,000 per year" and
    # "salary range is 98,000 - 121,000 USD". Budgets and revenue are written the same way,
    # so both need a pay word earlier in the same sentence.
    $word = '(?i)\b(?:pay|salary|salaries|wages?|compensation|earnings|hourly rate)\b[^$.!?;\d]{0,80}?'
    $num  = { param($n) '(?<' + $n + '>\d{1,3}(?:,\d{3})+(?:\.\d{2})?|\d{2,3}(?:\.\d)?k\b|\d{1,3}(?:\.\d{2})?(?![\d,]))' }
    $unitAfter = '(?:\s*USD\b)?\s*(?<unit>per (?:hour|year|annum)\b|an hour\b|a year\b|hourly\b|annually\b|/ ?(?:hr|hour|yr|year)\b)?'
    foreach ($p in @(
        ($word + 'between\s+(?:USD\s*)?\$\s?' + (& $num 'lo') + '(?:\s*USD)?\s+and\s+(?:USD\s*)?\$?\s?' + (& $num 'hi') + $unitAfter),
        ($word + '(?:USD\s*' + (& $num 'lo') + $dash + (& $num 'hi') + '|' + (& $num 'lo') + '(?:\s*USD)?' + $dash + (& $num 'hi') + '(?=\s*USD\b))' + $unitAfter)
    )) {
        $m = [regex]::Match($Text, $p)
        if (-not $m.Success) { continue }
        $lo = $m.Groups['lo'].Value; $hi = $m.Groups['hi'].Value
        $hour = $m.Groups['unit'].Value -match '(?i)h(ou)?r'
        # A figure under 1,000 is an hourly rate only when the posting says so.
        if (-not $hour -and "$lo $hi" -match '(?i)(^| )\d{1,3}(\.\d{2})?( |$)') { continue }
        $unit = if ($hour) { ' per hour' } elseif ($m.Groups['unit'].Value) { ' per year' } else { '' }
        return ('${0} - ${1}{2}' -f $lo, $hi, $unit)
    }
    return ''
}

function Test-TitleMatch {
    param([string]$Title)
    foreach ($p in $Config.TitleProtect) { if ($Title -match "(?i)$p") { return @{ Ok=$true;  Reason="title protected: $p" } } }
    foreach ($p in $Config.TitleExclude) { if ($Title -match "(?i)$p") { return @{ Ok=$false; Reason="title excluded: $p" } } }
    foreach ($p in $Config.TitleInclude) { if ($Title -match "(?i)$p") { return @{ Ok=$true;  Reason="title matched: $p" } } }
    return @{ Ok=$false; Reason='title did not match any target keyword' }
}

function Test-IsRemote {
    param([string]$Location)
    if ([string]::IsNullOrWhiteSpace($Location)) { return $false }
    foreach ($p in $Config.RemotePatterns) { if ($Location -match "(?i)$p") { return $true } }
    return $false
}

function Test-IsRemoteTitle {
    <# True when the TITLE states a remote arrangement. See RemoteTitlePatterns
       for why that list is narrower than RemotePatterns. Added 2026-09-21. #>
    param([string]$Title)
    if ([string]::IsNullOrWhiteSpace($Title)) { return $false }
    foreach ($p in $Config.RemoteTitlePatterns) { if ($Title -match "(?i)$p") { return $true } }
    return $false
}

function Test-IsRequisitionId {
    <# True when a Workday bulletField actually looks like a requisition id rather
       than a location list, a posting date or a time type. See Get-WorkdayJobs for
       why the first bullet cannot be trusted. Added 2026-09-25. #>
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
    $v = $Value.Trim()
    if ($v.Length -gt 40) { return $false }
    if ($v -match '[,|]') { return $false }
    if ($v -notmatch '\d') { return $false }
    if (@($v -split '\s+').Count -gt 3) { return $false }
    # "5 Days Ago", "2 Locations", "Posted Today" all carry a digit and fit in three
    # words, so the shape test alone is not enough to tell them from JR10001.
    if ($v -match '(?i)\b(days?|hours?|weeks?|months?|ago|posted|locations?|remote|onsite|hybrid|full|part|time)\b') { return $false }
    return $true
}

function Test-LooksLikeLocationList {
    <# True when a Workday bulletField is carrying place names. Deliberately narrow:
       a bullet that is neither a requisition id nor a location is dropped rather
       than folded into either field. Added 2026-09-25. #>
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
    $v = $Value.Trim()
    if ($v -match '(?i)^\s*\d+\s+locations?\s*$') { return $true }
    if ($v -match '\|') { return $true }
    if ($v -match ',\s*[A-Za-z]{2}\b') { return $true }
    if ($v -match '(?i),\s*(United States|USA|Canada)\b') { return $true }
    if ($v -match '(?i)^\s*(remote|hybrid|on-?site)\s*$') { return $true }
    return $false
}

function Resolve-WorkdayBullets {
    <# Splits a Workday bulletFields array into the requisition id and any location
       text it is carrying, given the locationsText already read from the row.
       Returns @{ ReqId=<string or ''>; Location=<string> }. Added 2026-09-25.

       Kept as its own function so the filter suite can test the real mapping rather
       than a copy of it -- this is the code path that lost a twelve-city req. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Named for the Workday bulletFields array it resolves; the filter suite calls it by this name.')]
    param([object[]]$Bullets, [string]$Location)
    $out = @{ ReqId = ''; Location = $Location }
    $clean = @($Bullets |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        ForEach-Object { ([string]$_).Trim() })
    if ($clean.Count -eq 0) { return $out }

    $ids = @($clean | Where-Object { Test-IsRequisitionId $_ })
    if ($ids.Count -gt 0) { $out.ReqId = $ids[0] }

    $places = @($clean | Where-Object {
        -not (Test-IsRequisitionId $_) -and (Test-LooksLikeLocationList $_) })
    if ($places.Count -gt 0) {
        $extra = ($places -join ' | ')
        if ([string]::IsNullOrWhiteSpace($out.Location)) { $out.Location = $extra }
        elseif ($out.Location -ne $extra) { $out.Location = "$($out.Location) | $extra" }
    }
    return $out
}

function Test-LocationMatch {
    param([string]$Location, [string]$Title)
    if ([string]::IsNullOrWhiteSpace($Location)) { return @{ Ok=$true; Reason='location not stated'; Check='' } }

    # A MALFORMED LOCATION IS UNKNOWN, NOT OUT OF AREA. Added 2026-09-25.
    #
    # iCIMS served a remote engineering req with the literal stub "US-". That is not
    # null and not whitespace, so it fell past every check below to the out-of-scope
    # return at the bottom and the req was screened out as though it named a city in
    # another state. It was remote and dead centre on the requirements -- the best
    # lead of that week, lost to a punctuation artefact.
    #
    # A string that names no place cannot disqualify one. Bare-country and placeholder
    # values go to the Remote flag and the posting body with a CHECK attached, the same
    # way a blank field already did.
    $bare = ($Location -replace '[^A-Za-z]', '').ToUpperInvariant()
    if ($bare -in @('', 'US', 'USA', 'UNITEDSTATES', 'NA', 'TBD', 'VARIOUS', 'MULTIPLE', 'ANY', 'NATIONWIDE')) {
        return @{ Ok=$true; Reason="location field unusable -- kept for judgement: $Location"
                  Check='CHECK: the location field was a stub; confirm the worksite from the posting body' }
    }

    # Always disqualifying, remote or not. Checked BEFORE the title, so a title
    # that says Remote cannot rescue a req filed against Bengaluru or London.
    foreach ($p in $Config.LocationExclude) {
        if ($Location -match "(?i)$([regex]::Escape($p))") { return @{ Ok=$false; Reason="location excluded: $p"; Check='' } }
    }

    # Remote skips the commute rules entirely -- Test-RemoteFlags screens it instead
    if (Test-IsRemote $Location) { return @{ Ok=$true; Reason='remote'; Check='' } }
    if (Test-IsRemoteTitle $Title) {
        return @{ Ok=$true; Reason="remote stated in title -- location field says $Location"; Check='' }
    }

    # MULTI-LOCATION REQS ARE UNKNOWN, NOT DISQUALIFIED. Added 2026-09-19.
    #
    # The loops below return on the FIRST disqualifying city anywhere in the string, so
    # a req posted to every office -- "Atlanta, GA | Washington, DC | Chicago, IL |
    # New York, NY" -- died on the DC in the middle. That is how a REMOTE req on a
    # multi-office listing was dropped on 2026-09-18, on a day it was worth reading.
    # An earlier note had predicted this and called it latent; it was not latent, it
    # was live and costing real leads.
    #
    # A list of cities tells us the employer will place this somewhere, not that it is
    # out of reach, so it goes to THE READER rather than to the screened pile. Single-city
    # postings are unaffected: "Palo Alto, CA" is still correctly dropped.
    $cityCount = @($Location -split '\s*\|\s*' | Where-Object { $_.Trim() }).Count
    if ($cityCount -gt 1 -or $Location -match '^\s*\d+\s+Locations?\s*$') {
        return @{ Ok=$true; Reason="multiple locations -- kept for judgement: $Location"; Check='' }
    }

    foreach ($p in $Config.CommuteExclude) {
        if ($Location -match "(?i)$([regex]::Escape($p))") { return @{ Ok=$false; Reason="not commutable: $p"; Check='' } }
    }
    # A REGION IS A QUESTION, NOT AN ANSWER. Added 2026-10-12 after measuring the
    # real filter against real strings rather than reasoning about it.
    #
    # "Greater <City> Area" matched LocationInclude on the city's own name and
    # sailed through with NO FLAG -- while CommuteExclude correctly rejects the
    # outlying cities INSIDE that region. An employer naming one of those cities got
    # screened; the same employer naming the region got waved through. The mirror
    # case was worse: a sub-region name ("Eastshore, ST" in the tests) matched
    # nothing and was DROPPED outright by an earlier, city-only check.
    #
    # Two silent failures in opposite directions, which is the class this toolset
    # exists to prevent. Ordering is load-bearing: AFTER CommuteExclude, because a
    # region phrase naming an excluded city is fairly dropped; BEFORE
    # LocationInclude, so a substring match cannot pre-empt the question.
    foreach ($r in $Config.RegionCheck) {
        if ($Location -match "(?i)$([regex]::Escape($r))") {
            $note = if ($Config.RegionCheckNote) { $Config.RegionCheckNote }
                    else { 'a region was named instead of a city -- confirm the worksite' }
            return @{ Ok=$true; Reason="region named, not a city -- kept for judgement: $Location"
                      Check="CHECK: $note" }
        }
    }

    foreach ($p in $Config.LocationInclude) {
        if ($Location -match "(?i)$([regex]::Escape($p))") {
            # A CITY CAN BE TOO COARSE TO DECIDE FROM. These are in scope on paper,
            # but only part of each is reachable and the worksite address settles
            # it, so they travel with a question rather than a verdict.
            foreach ($e in $Config.WorksiteCheck) {
                if ($Location -match "(?i)\b$([regex]::Escape($e))\b") {
                    $note = if ($Config.WorksiteCheckNote) { $Config.WorksiteCheckNote }
                            else { 'this city is only partly in scope -- confirm the worksite street address' }
                    return @{ Ok=$true; Reason='location in scope'; Check="CHECK: $note" }
                }
            }
            return @{ Ok=$true;  Reason='location in scope'; Check='' }
        }
    }
    return @{ Ok=$false; Reason="location out of scope: $Location"; Check='' }
}

function Test-ComplianceTitleOnly {
    <# True when the ONLY reason a posting matched TitleInclude is the compliance
       title family. Those reqs have to show IT context in the body to survive.
       Added 2026-09-30. #>
    param([string]$Title)
    if ([string]::IsNullOrWhiteSpace($Title)) { return $false }
    $compliance = @('compliance analyst','controls analyst','\bgrc\b')
    $matchedCompliance = $false
    foreach ($p in $compliance) { if ($Title -match "(?i)$p") { $matchedCompliance = $true; break } }
    if (-not $matchedCompliance) { return $false }
    # The TITLE itself can carry the context -- "IT Compliance Analyst",
    # "Information Security Compliance Analyst". TitleInclude has no bare 'IT'
    # pattern (only 'it audit', 'it analyst' and siblings), so without this check
    # a title that announces IT context would still be judged compliance-only.
    if (@(Test-ItContext $Title).Count -gt 0) { return $false }
    # If any OTHER target keyword also matches, the posting stands on its own.
    foreach ($p in $Config.TitleInclude) {
        if ($compliance -contains $p) { continue }
        if ($Title -match "(?i)$p") { return $false }
    }
    return $true
}

function Test-PropertyAssetManager {
    <# Returns the property words that show an asset-manager title is about real
       estate, not IT; empty when it is not, or cannot be told. Added 2026-11-23
       (1.15.1) after "Affordable Housing - Asset Manager" reached the board on
       TitleProtect 'asset manager', which exists for IT and software asset managers.

       Only titles in the asset-management family are judged. A title that names
       IT (IT, software, hardware, ITAM, licensing, technology) is never judged.
       A property word in the TITLE is enough. In the TEXT it takes two different
       property words and no IT asset word, because one "residential" or "tenant"
       can turn up in a benefits paragraph. No text means no verdict: an empty
       body is a fetch failure, not evidence (the 2026-09-09 rule). #>
    param([string]$Title, [string]$Text)
    $hits = @()
    if ([string]::IsNullOrWhiteSpace($Title) -or $Title -notmatch '(?i)asset\s*manag') { return $hits }
    if ($Title -match '(?i)\bIT\b|\bITAM\b|software|hardware|licens|technolog|digital|\bSAM\b|\bHAM\b|endpoint|cmdb') { return $hits }

    $property = [ordered]@{
        'affordable housing' = 'affordable\s+housing'
        'real estate'        = 'real\s+estate'
        'property'           = '\bpropert(y|ies)\b'
        'multifamily'        = 'multi-?\s?family'
        'LIHTC'              = '\bLIHTC\b|low[- ]income\s+housing\s+tax\s+credit'
        'tenants'            = '\btenants?\b|\bresidents?\b'
        # Not counted again when it is the second word of "affordable housing".
        'housing'            = '(?<!affordable\s)\bhousing\b'
        'apartments'         = '\bapartments?\b'
        'leasing'            = '\blease[- ]?up\b|\bleasing\b|\boccupancy\b'
        'HUD'                = '\bHUD\b'
        'capital needs'      = 'capital\s+needs|replacement\s+reserves?'
    }
    $inTitle = @($property.Keys | Where-Object { $Title -match ('(?i)' + $property[$_]) })
    if ($inTitle.Count -gt 0) { return $inTitle }

    if ([string]::IsNullOrWhiteSpace($Text)) { return $hits }
    $itAsset = '(?i)\bITAM\b|\bIT\s+asset|software\s+(asset|licens)|hardware\s+asset|\bCMDB\b|ServiceNow|Flexera|licen[sc]e\s+(compliance|management|optimi)|endpoint|information\s+technology'
    if ($Text -match $itAsset) { return $hits }
    $inText = @($property.Keys | Where-Object { $Text -match ('(?i)' + $property[$_]) })
    if ($inText.Count -ge 2) { return $inText }
    return $hits
}

function Test-BrandLicensing {
    <# Returns the words that show a licensing title is about brands or consumer
       products, not software; empty when it is not, or cannot be told. Added
       2026-11-30 (1.16.2) after "Licensing Manager - Toys & Games" reached the
       candidates on TitleProtect 'licens.*manager', which exists for software
       licensing managers.

       Only titles containing "licens" are judged. A title that names software or
       IT (IT, software, SAM, ITAM, asset, technology, SaaS, cloud, subscription)
       is never judged. A product or brand word in the TITLE is enough. In the
       TEXT it takes two different brand-licensing words and no software-licensing
       word. No text means no verdict, as for the property asset-manager gate. #>
    param([string]$Title, [string]$Text)
    $hits = @()
    if ([string]::IsNullOrWhiteSpace($Title) -or $Title -notmatch '(?i)licens') { return $hits }
    if ($Title -match '(?i)\bIT\b|software|\bSAM\b|\bITAM\b|asset|technolog|\bSaaS\b|cloud|subscription') { return $hits }

    $inTitleWords = [ordered]@{
        'toys'              = '\btoys?\b'
        'games'             = '\bgames?\b'
        'consumer products' = 'consumer\s+products?'
        'brand'             = '\bbrands?\b'
        'merchandise'       = '\bmerchandis'
        'entertainment'     = '\bentertainment\b'
        'character'         = '\bcharacters?\b'
        'apparel'           = '\bapparel\b'
        'promotions'        = '\bpromotions?\b'
    }
    $inTitle = @($inTitleWords.Keys | Where-Object { $Title -match ('(?i)' + $inTitleWords[$_]) })
    if ($inTitle.Count -gt 0) { return $inTitle }

    if ([string]::IsNullOrWhiteSpace($Text)) { return $hits }
    $software = '(?i)software\s+(asset|licens)|licen[sc]e\s+(compliance|management|optimi|entitlement)|\bSAM\b|\bITAM\b|Flexera|ServiceNow|\bSaaS\b|true-?ups?\b'
    if ($Text -match $software) { return $hits }
    $brandWords = [ordered]@{
        'licensees'         = '\blicensees?\b'
        'licensed products' = 'licensed\s+(products?|merchandise|goods)'
        'toys'              = '\btoys?\b'
        'consumer products' = 'consumer\s+products?'
        'merchandise'       = '\bmerchandis'
        'royalties'         = '\broyalt(y|ies)\b'
        'brand licensing'   = '\bbrand\s+(licensing|management|partners?|guidelines|assurance|services)\b'
        'retail'            = '\bretail(ers?)?\b'
    }
    $inText = @($brandWords.Keys | Where-Object { $Text -match ('(?i)' + $brandWords[$_]) })
    if ($inText.Count -ge 2) { return $inText }
    return $hits
}

function Test-ProviderLicensing {
    <# Returns the words that show a licensing title is about licensing clinicians
       or care providers (state licences, provider networks, credentialing), not
       software; empty when it is not, or cannot be told. Added 2026-12-15 (1.17.6)
       after "Licensing Senior Associate" at a clinic matched the
       bare 'licensing' title include.

       Same shape as Test-BrandLicensing: only titles containing "licens" are
       judged, and one naming software or IT never is. A clinical word in the
       TITLE is enough. In the TEXT it takes two different provider-licensing
       words and no software-licensing word. No text means no verdict. #>
    param([string]$Title, [string]$Text)
    $hits = @()
    if ([string]::IsNullOrWhiteSpace($Title) -or $Title -notmatch '(?i)licens') { return $hits }
    if ($Title -match '(?i)\bIT\b|software|\bSAM\b|\bITAM\b|asset|technolog|\bSaaS\b|cloud|subscription') { return $hits }

    $inTitleWords = [ordered]@{
        'provider'      = '\bproviders?\b'
        'clinical'      = '\bclinic(al|ian)?s?\b'
        'medical'       = '\bmedical\b'
        'nursing'       = '\bnurs(e|es|ing)\b'
        'credentialing' = '\bcredential'
        'therapist'     = '\btherap(y|ist)'
    }
    $inTitle = @($inTitleWords.Keys | Where-Object { $Title -match ('(?i)' + $inTitleWords[$_]) })
    if ($inTitle.Count -gt 0) { return $inTitle }

    if ([string]::IsNullOrWhiteSpace($Text)) { return $hits }
    $software = '(?i)software\s+(asset|licens)|licen[sc]e\s+(compliance|management|optimi|entitlement)|\bSAM\b|\bITAM\b|Flexera|ServiceNow|\bSaaS\b|true-?ups?\b'
    if ($Text -match $software) { return $hits }
    $providerWords = [ordered]@{
        'provider network'   = '\bprovider\s+(network|types?|enrollment|licens)'
        'clinicians'         = '\bclinicians?\b'
        'patients'           = '\bpatients?\b'
        'state licensing'    = '\bstate\s+(licens\w*|boards?)\b|\blicensing\s+boards?\b|\bboards?\s+of\s+(nursing|medicine|dietetics|pharmacy)'
        'credentialing'      = '\bcredentialing\b'
        'care professionals' = '\b(dietitians?|nurses?|physicians?|therapists?|practitioners?)\b'
        'payers'             = '\bpayers?\b'
    }
    $inText = @($providerWords.Keys | Where-Object { $Text -match ('(?i)' + $providerWords[$_]) })
    if ($inText.Count -ge 2) { return $inText }
    return $hits
}

function ConvertTo-AppliedUrl {
    <# A posting URL reduced to what identifies it: no scheme, no www., no query
       or fragment, no trailing slash, lower case. Tracking parameters (?source=,
       ?trid=) differ between the link you applied from and the one a provider
       returns, and they must not stop a match. Added 2026-11-24 (1.16.0). #>
    param([string]$Url)
    if ([string]::IsNullOrWhiteSpace($Url)) { return '' }
    $u = ($Url.Trim() -split '[?#]')[0]
    $u = $u -replace '(?i)^https?://', '' -replace '(?i)^www\.', ''
    return $u.TrimEnd('/').ToLowerInvariant()
}

function Read-AppliedList {
    <# Reads Sweeps\_applied.txt into keys and URLs. Added 2026-11-24 (1.16.0)
       after a req applied to three days earlier came back as a new candidate:
       the seen-state only knows what the sweep itself has reported, not what
       you applied to from a board, a referral or another listing.

       One entry per line. A line starting with http is a posting URL; a line
       with a | is Source|ReqId, the candidates files' two columns. Blank
       lines and # comments are skipped; anything else is returned in Bad so the
       run can say which lines it could not use. Keys compare case-blind. #>
    param([string[]]$Line)
    $keys = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $urls = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $bad  = @()
    foreach ($raw in @($Line)) {
        $s = ("$raw" -replace '\s+#.*$', '').Trim()
        if (-not $s -or $s.StartsWith('#')) { continue }
        if ($s -match '(?i)^https?://\S+$') { [void]$urls.Add((ConvertTo-AppliedUrl $s)); continue }
        if ($s -match '^([A-Za-z]+)\s*\|\s*(\S.*)$') { [void]$keys.Add(('{0}|{1}' -f $Matches[1], $Matches[2].Trim())); continue }
        $bad += $s
    }
    return @{ Keys = $keys; Urls = $urls; Bad = $bad }
}

function Get-PostingScope {
    <# Whose numbering a source's posting numbers belong to, or '' when the provider
       numbers postings for all its employers together. Added 1.23.1: Workday, iCIMS,
       ADP and others let every employer count for itself, so two employers had a
       posting X-1001 and the second was hidden as already seen. Two career sites of one
       Workday tenant share their numbers, and still count as one. Oracle, Eightfold
       and Taleo carry the employer in the ReqId itself. Pure. #>
    param([hashtable]$Src)
    $get = { param($k) if ($Src.ContainsKey($k) -and $Src[$k]) { ([string]$Src[$k]).Trim() } else { '' } }
    $s = switch ([string]$Src.Provider) {
        'Workday'        { & $get 'Tenant' }
        'UltiPro'        { & $get 'Tenant' }
        'Dayforce'       { & $get 'Namespace' }
        'ADP'            { $my = & $get 'MyJobs'; if ($my) { $my } else { & $get 'Cid' } }
        'iCIMS'          { (& $get 'BaseUrl') -replace '(?i)^https?://', '' -replace '/.*$', '' }
        'SuccessFactors' { (& $get 'BaseUrl') -replace '(?i)^https?://', '' -replace '/.*$', '' }
        default          { '' }
    }
    return ([string]$s).ToLowerInvariant()
}

function Get-PostingId {
    <# The posting's own id where the provider lists several postings under one
       requisition number (Dayforce), else ''. Pure. #>
    param($Posting)
    if ($Posting.PSObject.Properties.Name -contains 'PostingId') { return [string]$Posting.PostingId }
    return ''
}

function Get-PostingKey {
    <# The key a posting is remembered by. "id" keeps a posting id apart from a
       requisition number, since both can be small numbers at one employer. Pure. #>
    param($Posting)
    if (-not $Posting.Scope) { return "$($Posting.Source)|$($Posting.ReqId)" }
    $id = Get-PostingId $Posting
    if ($id) { return "$($Posting.Source)|$($Posting.Scope)|id$id" }
    return "$($Posting.Source)|$($Posting.Scope)|$($Posting.ReqId)"
}

function Get-OldKey {
    <# The keys an earlier version used for a posting, newest first, each with the
       mark that ends its use: @{ Key; Mark }. Before 1.23.3 a Dayforce key held the
       requisition number, and before 1.23.1 no key named the employer. Pure. #>
    param($Posting)
    if (-not $Posting.Scope) { return }
    if (Get-PostingId $Posting) { @{ Key = "$($Posting.Source)|$($Posting.Scope)|$($Posting.ReqId)"; Mark = "_id|$($Posting.Source)|$($Posting.Scope)" } }
    @{ Key = "$($Posting.Source)|$($Posting.ReqId)"; Mark = "_scope|$($Posting.Source)|$($Posting.Scope)" }
}

function Get-SeenKey {
    <# The entry in the state table that says an earlier run reported this posting, or
       '' when none does. An old key counts until its employer has been read once under
       the new ones (its mark), unless two postings in this run could both own it: then
       nothing says whose it was, and showing a posting twice costs less than hiding
       one. Pure. #>
    param($Posting, [hashtable]$Seen, [hashtable]$Shared)
    if ($Seen.ContainsKey([string]$Posting.Key)) { return [string]$Posting.Key }
    foreach ($o in @(Get-OldKey $Posting)) {
        if ($Seen.ContainsKey($o.Key) -and -not $Seen.ContainsKey($o.Mark) -and -not $Shared.ContainsKey($o.Key)) { return $o.Key }
    }
    return ''
}

function Test-SeenPosting {
    <# True when an earlier run reported this posting. Pure. #>
    param($Posting, [hashtable]$Seen, [hashtable]$Shared)
    return [bool](Get-SeenKey $Posting $Seen $Shared)
}

function Get-SharedNumber {
    <# The old-style keys that more than one employer, or more than one posting with
       its own id, uses in this run. Pure. #>
    param([object[]]$Posting)
    $first = @{}; $shared = @{}
    foreach ($p in @($Posting | Where-Object { $_ -and $_.Scope })) {
        $owner = "$($p.Scope)|$(Get-PostingId $p)"
        foreach ($o in @(Get-OldKey $p)) {
            if (-not $first.ContainsKey($o.Key)) { $first[$o.Key] = $owner } elseif ($first[$o.Key] -ne $owner) { $shared[$o.Key] = $true }
        }
    }
    return $shared
}

function Add-RepeatScreen {
    <# Screens out the copies of one posting: same employer, number, title and place,
       each listed under its own id. The newest copy stays, or none when an earlier run
       reported a copy that is still listed. Returns how many it screened out. #>
    param([object[]]$Posting, [object[]]$New)
    $isNew = @{}; $kept = @{}; $seenOne = @{}; $count = 0
    foreach ($p in @($New | Where-Object { $_ -and (Get-PostingId $_) })) { $isNew[[string]$p.Key] = $true }
    foreach ($p in @($Posting | Where-Object { $_ -and (Get-PostingId $_) })) {
        $same = $p.Source, $p.Scope, $p.ReqId, $p.Title, $p.Location -join '|'
        if (-not $isNew.ContainsKey([string]$p.Key)) { $seenOne[$same] = $true; continue }
        if (-not $kept.ContainsKey($same) -or [string]::CompareOrdinal([string]$p.Posted, [string]$kept[$same].Posted) -gt 0) { $kept[$same] = $p }
    }
    foreach ($p in @($New | Where-Object { $_ -and (Get-PostingId $_) })) {
        $same = $p.Source, $p.Scope, $p.ReqId, $p.Title, $p.Location -join '|'
        if (-not $seenOne.ContainsKey($same) -and [object]::ReferenceEquals($p, $kept[$same])) { continue }
        $p.Screen = 'out'; $p.Reason = 'copy of another posting: same number, title and place'; $count++
    }
    return $count
}
function Add-SeenPosting {
    <# Records a run's postings in the state table, and returns how many entries that
       added. A posting known by its old key keeps the date it was first seen. #>
    param([object[]]$Posting, [hashtable]$Seen, [hashtable]$Shared, [string]$Stamp)
    $before = $Seen.Count; $marks = @{}
    foreach ($p in @($Posting | Where-Object { $_ })) {
        foreach ($o in @(Get-OldKey $p)) { $marks[$o.Mark] = $true }
        if ($Seen.ContainsKey([string]$p.Key)) { continue }
        $known = Get-SeenKey $p $Seen $Shared
        $Seen[[string]$p.Key] = if ($known) { $Seen[$known] } else { $Stamp }
    }
    # Marked last: a mark ends the use of the old keys, and the rows above still need them.
    foreach ($m in $marks.Keys) { if (-not $Seen.ContainsKey($m)) { $Seen[$m] = $Stamp } }
    return ($Seen.Count - $before)
}

function Save-SeenState {
    <# Writes the state file. A failure is an ERROR in the log, not a stop. #>
    param([hashtable]$Seen, [string]$Path)
    try {
        $Seen | ConvertTo-Json -Depth 3 | Out-File -FilePath $Path -Encoding UTF8
        Write-Log "State updated: $(Get-SeenCount $Seen) requisitions now tracked."
    } catch {
        Write-Log "Could not write the state file -- the next run will re-report these postings. $($_.Exception.Message)" 'ERROR'
    }
}

function Get-SeenCount {
    <# Postings in the state table, without the _scope and _id marks. Pure. #>
    param([hashtable]$Seen)
    return @($Seen.Keys | Where-Object { $_ -notlike '_scope|*' -and $_ -notlike '_id|*' }).Count
}

function Test-AppliedPosting {
    <# True when a posting is on the applied list, by key or by URL. #>
    param($Posting, $Applied)
    if ($null -eq $Posting -or $null -eq $Applied) { return $false }
    if ($Posting.ReqId -and $Applied.Keys.Contains("$($Posting.Source)|$($Posting.ReqId)")) { return $true }
    $u = ConvertTo-AppliedUrl ([string]$Posting.Url)
    return [bool]($u -and $Applied.Urls.Contains($u))
}

function Test-ItContext {
    <# Returns the IT-context signals found in posting text. One is enough: unlike
       Test-DeveloperRole, which hunts a job in disguise and wants corroboration,
       this only has to establish the posting is about computers. Added 2026-09-30. #>
    param([string]$Text)
    $hits = @()
    if ([string]::IsNullOrWhiteSpace($Text)) { return $hits }
    foreach ($p in $Config.ItContextSignals) {
        if ($Text -match "(?i)$p") { $hits += $p }
    }
    return $hits
}

function Test-DeveloperRole {
    <# Returns the matched signal names when a posting reads like a software
       engineering job wearing a systems title. Two or more is the threshold. #>
    param([string]$Text)
    $hits = @()
    if ([string]::IsNullOrWhiteSpace($Text)) { return $hits }
    foreach ($label in $Config.DeveloperSignals.Keys) {
        if ($Text -match $Config.DeveloperSignals[$label]) { $hits += $label }
    }
    if ($hits.Count -lt 2) { return @() }
    return $hits
}

function Test-RemoteFlags {
    <# Screens the posting TEXT of a remote req. Returns @{ Block=<string or ''>;
       Flags=@(<string>...) }. Block is absolute; Flags are appended to Reason so
       the warning travels with the lead instead of killing it. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Tests the whole set of remote-work flags and returns them as a list; the filter suite calls it by this name.')]
    param([string]$Text)
    $result = @{ Block = ''; Flags = @() }
    if ([string]::IsNullOrWhiteSpace($Text)) { return $result }

    foreach ($p in $Config.RemoteBlock) {
        if ($Text -match "(?is)$p") { $result.Block = 'remote role excludes your state of residence'; return $result }
    }
    foreach ($label in $Config.RemoteFlag.Keys) {
        foreach ($p in $Config.RemoteFlag[$label]) {
            if ($Text -match "(?is)$p") { $result.Flags += $label; break }
        }
    }
    return $result
}

function ConvertTo-PostedDate {
    <# A posted date as yyyy-MM-dd. PowerShell 7 turns an ISO timestamp into a
       DateTime while parsing JSON, and "$value" then prints it in US format with
       a time ("12/03/2026 22:14:00"); Windows PowerShell 5.1 keeps the text.
       Either way the result is the date alone (1.17.3, after an ADP row showed a
       time later than the sweep itself). A "Z" timestamp arrives as a UTC
       DateTime and one with no offset as an unspecified one, so both keep the
       date written in the source. Text that is not a date passes through.
       Since 1.17.5 every posting goes through here (New-Posting and the detail
       fill-ins), and a Unix time in seconds (10 digits) or milliseconds (13
       digits, Lever's createdAt) becomes its UTC date. #>
    param($Value)
    if ($null -eq $Value) { return '' }
    if ($Value -is [datetimeoffset]) { $Value = $Value.DateTime }
    if ($Value -is [datetime]) { return $Value.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) }
    $text = "$Value".Trim()
    if ($text -match '^\d{4}-\d{2}-\d{2}') { return $Matches[0] }
    if ($text -match '^\d{13}$') { return [datetimeoffset]::FromUnixTimeMilliseconds([int64]$text).UtcDateTime.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) }
    if ($text -match '^\d{10}$') { return [datetimeoffset]::FromUnixTimeSeconds([int64]$text).UtcDateTime.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) }
    return $text
}

function New-Posting {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Builds a posting object in memory; it changes no system state.')]
    param($Source,$Company,$Title,$Location,$Url,$ReqId,$Posted,$Content)
    [pscustomobject][ordered]@{
        Key         = "$Source|$ReqId"
        Scope       = ''
        Source      = $Source
        Company     = $Company
        Title       = ($Title -replace '\s+',' ').Trim()
        Location    = ($Location -replace '\s+',' ').Trim()
        ReqId       = "$ReqId"
        Posted      = ConvertTo-PostedDate $Posted
        Url         = $Url
        Pay         = Get-PayRange $Content
        Degree      = Get-DegreeFlag $Content
        NeedsLicence= [bool](Test-LicenceRequired $Content)
        Remote      = $false
        Screen      = ''
        Reason      = ''
        Content     = $Content
    }
}

# ============================================================================
#  PROVIDERS -- each returns a list of postings; failures are reported, not fatal
# ============================================================================

function Get-JsonValue {
    <# A property of a parsed JSON row, or $null when the row does not have it.
       Under StrictMode a bare $row.title throws on a row that lacks the field, and
       inside a provider loop that one throw loses the WHOLE source: externalPath on
       2026-09-17, title on 2026-11-09. Read optional fields through this. #>
    param($Object, [string]$Name)
    if ($null -ne $Object -and $Object.PSObject.Properties.Name -contains $Name) { return $Object.$Name }
    return $null
}

# ---- Public board pages, the fallback for a list API (1.24.0) ----------------
# Greenhouse, Lever and Ashby each publish the same board twice: as an API, which
# is read first, and as the page visitors see. When the API stops answering, the
# page is read once instead and a warning says so. The ids are the same on both, so
# nothing already seen comes back as new. The page has no posting text, so that is
# fetched from the posting's own page, and only for the postings that pass the
# title and place screens. robots.txt on all three hosts allows these pages.

function Get-BoardPage {
    <# A public page as @{ Html; Uri }, with Uri the address it ended up at. Throws
       when that is off the provider's own host: some employers send visitors on to
       a site of their own, which this cannot read. -Once skips the retries. #>
    param([string]$Uri, [string]$HostPattern, [switch]$Once)
    $t = $script:WebTimeout
    $get = { Invoke-WebRequest -Uri $Uri -UserAgent $UserAgent -UseBasicParsing @t }
    $r = if ($Once) { & $get } else { Invoke-WithRetry -Label (($Uri -split '\?')[0]) -Uri $Uri -Action $get }
    # Windows PowerShell 5.1 has the final address in ResponseUri, PowerShell 7 in RequestMessage.
    $base = $r.BaseResponse
    $end = Get-JsonValue $base 'ResponseUri'
    if (-not $end) { $end = Get-JsonValue (Get-JsonValue $base 'RequestMessage') 'RequestUri' }
    if (-not $end) { $end = [uri]$Uri }
    if ($end.Host -notmatch $HostPattern) { throw "the page sends visitors to $($end.Host)" }
    return @{ Html = [Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()); Uri = $end.AbsoluteUri }
}

function Get-JsonBlock {
    <# The object or list that follows "Name": in a page, as its own JSON text, or ''
       when it is missing or cut short. Brackets inside strings are not counted. Pure. #>
    param([string]$Text, [string]$Name)
    $m = [regex]::Match([string]$Text, '"' + [regex]::Escape($Name) + '"\s*:\s*(?=[\[{])')
    if (-not $m.Success) { return '' }
    $start = $m.Index + $m.Length
    $depth = 0
    foreach ($x in [regex]::new('"[^"\\]*(?:\\.[^"\\]*)*"|[\[\]{}]').Matches($Text, $start)) {
        if ($x.Value -eq '[' -or $x.Value -eq '{') { $depth++ }
        elseif ($x.Value -eq ']' -or $x.Value -eq '}') {
            $depth--
            if ($depth -eq 0) { return $Text.Substring($start, $x.Index + 1 - $start) }
        }
    }
    return ''
}

function Get-LdPosting {
    <# The JobPosting block of a posting page, or $null when there is none. Pure. #>
    param([string]$Html)
    foreach ($m in [regex]::Matches([string]$Html, '(?is)<script[^>]+application/ld\+json[^>]*>(.*?)</script>')) {
        $j = $null
        try { $j = $m.Groups[1].Value | ConvertFrom-Json }
        catch { Write-Verbose "an ld+json block did not parse: $($_.Exception.Message)"; continue }
        foreach ($o in @($j)) { if ([string](Get-JsonValue $o '@type') -eq 'JobPosting') { return $o } }
    }
    return $null
}

function Read-ListOrBoardPage {
    <# The provider's list, or its public board page when the list fails. The list's
       own error is the one reported when the page fails as well. #>
    param([string]$Label, [scriptblock]$List, [scriptblock]$Page)
    try { return @(& $List) }
    catch {
        $first = $_
        $rows = @()
        try { $rows = @(& $Page) }
        catch {
            Write-Log "   $Label : the public board page could not be read either ($($_.Exception.Message))" 'WARN'
            throw $first
        }
        Write-Log "   $Label : the job list failed ($($first.Exception.Message)); read the public board page instead, $($rows.Count) postings" 'WARN'
        return $rows
    }
}

function New-BoardPagePosting {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Builds a posting object in memory; it changes no system state.')]
    param([string]$Provider, [string]$Company, $Row)
    $p = New-Posting -Source $Provider -Company $Company -Title $Row.Title -Location $Row.Location `
             -Url $Row.Url -ReqId $Row.Id -Posted $Row.Posted -Content ''
    return ($p | Add-Member -NotePropertyName DetailPath -NotePropertyValue $Row.Page -PassThru)
}

function Add-BoardPageDetail {
    <# Text, pay and date of a posting that came from a public board page. #>
    param($Posting)
    try {
        $h = (Get-BoardPage $Posting.DetailPath '(?i)(^|\.)(greenhouse\.io|lever\.co|ashbyhq\.com)$').Html
        $d = switch ($Posting.Source) {
            'Greenhouse' { ConvertFrom-GreenhousePage $h }
            'Lever'      { ConvertFrom-LeverPage $h }
            'Ashby'      { ConvertFrom-AshbyPage $h }
        }
        if ($null -eq $d) {
            Write-Log "  detail for $($Posting.Company) / $($Posting.Title) had no posting text in its page" 'WARN'
        } else {
            $Posting.Content = $d.Content
            if ($d.Posted -and -not $Posting.Posted) { $Posting.Posted = ConvertTo-PostedDate $d.Posted }
            $Posting.Pay          = if ($d.Pay) { $d.Pay } else { Get-PayRange $d.Content }
            $Posting.Degree       = Get-DegreeFlag $d.Content
            $Posting.NeedsLicence = [bool](Test-LicenceRequired $d.Content)
        }
    } catch {
        Write-Log "  detail fetch failed for $($Posting.Company) / $($Posting.Title): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

# ---- Greenhouse -------------------------------------------------------------

function ConvertFrom-GreenhouseBoard {
    <# One page of a public Greenhouse board as @{ Total; Pages; Rows }, or $null
       when the page holds no job list. Its updated_at moves almost daily for every
       posting, so the date is published_at. Pure. #>
    param([string]$Html)
    $t = Get-JsonBlock $Html 'jobPosts'
    if (-not $t) { return $null }
    $j = $t | ConvertFrom-Json
    $rows = @()
    foreach ($x in @(Get-JsonValue $j 'data')) {
        if ($null -eq $x) { continue }
        $rows += @{ Id = [string](Get-JsonValue $x 'id'); Title = [string](Get-JsonValue $x 'title'); Location = [string](Get-JsonValue $x 'location')
                    Url = [string](Get-JsonValue $x 'absolute_url'); Posted = (Get-JsonValue $x 'published_at'); Page = '' }
    }
    return @{ Total = [int](Get-JsonValue $j 'total'); Pages = [int](Get-JsonValue $j 'total_pages'); Rows = $rows }
}

function ConvertFrom-GreenhousePage {
    <# A Greenhouse posting page as @{ Content; Posted; Pay }, or $null. The pay
       ranges are kept apart from the text there, so they are put back after it. Pure. #>
    param([string]$Html)
    $t = Get-JsonBlock $Html 'jobPost'
    if (-not $t) { return $null }
    $j = $t | ConvertFrom-Json
    $body = Convert-HtmlToText ((@('introduction', 'content', 'conclusion') | ForEach-Object { [string](Get-JsonValue $j $_) }) -join "`n<br>")
    if (-not $body) { return $null }
    foreach ($r in @(Get-JsonValue $j 'pay_ranges')) {
        if ($null -eq $r) { continue }
        $two = foreach ($k in 'min', 'max') {
            $v = [string](Get-JsonValue $r $k)
            if ($v -match '^\d+(\.\d+)?$' -and [string](Get-JsonValue $r 'currency_type') -in '', 'USD') { '$' + (Format-AshbyAmount $v) } else { $v }
        }
        if ($two[0] -and $two[1]) { $body += "`n`n" + ('{0} {1} - {2}' -f [string](Get-JsonValue $r 'title'), $two[0], $two[1]).Trim() }
    }
    return @{ Content = $body; Posted = (Get-JsonValue $j 'published_at'); Pay = '' }
}

function Read-GreenhouseBoard {
    <# The postings of the public board, 50 to a page. #>
    param($Src)
    $page = Get-BoardPage "https://job-boards.greenhouse.io/$($Src.Token)" '(?i)(^|\.)greenhouse\.io$' -Once
    $base = ($page.Uri -split '\?')[0].TrimEnd('/')
    $b = ConvertFrom-GreenhouseBoard $page.Html
    if ($null -eq $b) { throw 'the page holds no job list' }
    $total = $b.Total; $pages = [math]::Min($b.Pages, 200)
    $rows = [ordered]@{}
    foreach ($x in $b.Rows) { $rows[$x.Id] = $x }
    for ($n = 2; $n -le $pages; $n++) {
        Start-Sleep -Milliseconds $script:Throttle
        try {
            $b = ConvertFrom-GreenhouseBoard (Get-BoardPage "$base`?page=$n" '(?i)(^|\.)greenhouse\.io$').Html
            if ($null -eq $b) { throw 'the page holds no job list' }
            foreach ($x in $b.Rows) { $rows[$x.Id] = $x }
        } catch {
            Write-Log "   Greenhouse $($Src.Company): board page $n of $pages failed ($($_.Exception.Message)); keeping the postings read so far" 'WARN'
            break
        }
    }
    if ($rows.Count -lt $total) { Write-Log "   Greenhouse $($Src.Company): the board says $total postings but $($rows.Count) were read" 'WARN' }
    $noTitle = 0
    foreach ($x in $rows.Values) {
        if ([string]::IsNullOrWhiteSpace($x.Title)) { $noTitle++; continue }
        $x.Page = "$base/jobs/$($x.Id)"
        New-BoardPagePosting 'Greenhouse' $Src.Company $x
    }
    if ($noTitle -gt 0) { Write-Log "   Greenhouse $($Src.Company): skipped $noTitle row(s) with no title" 'WARN' }
}

function Get-GreenhouseJobs {
    param($Src)
    return @(Read-ListOrBoardPage "Greenhouse $($Src.Company)" { Read-GreenhouseList $Src } { Read-GreenhouseBoard $Src })
}

function Read-GreenhouseList {
    param($Src)
    $uri = "https://boards-api.greenhouse.io/v1/boards/$($Src.Token)/jobs?content=true"
    $r = Invoke-Json $uri
    # A reply that is not a job list must not read as a board with no postings.
    if ($null -eq $r -or $r.PSObject.Properties.Name -notcontains 'jobs') { throw 'the API answered with no jobs list' }
    $out = @()
    $noTitle = 0
    foreach ($j in @(Get-JsonValue $r 'jobs')) {
        if ($null -eq $j) { continue }
        $title = [string](Get-JsonValue $j 'title')
        if ([string]::IsNullOrWhiteSpace($title)) { $noTitle++; continue }
        $loc = ''
        $l = Get-JsonValue $j 'location'
        if ($l) { $loc = [string](Get-JsonValue $l 'name') }
        $body = ''
        $c = Get-JsonValue $j 'content'
        # The API sends its HTML escaped (&lt;p&gt;), so it is decoded before the tags come off.
        if ($c) { $body = Convert-HtmlToText ([System.Net.WebUtility]::HtmlDecode([string]$c)) }
        # updated_at moves with every edit, so an old posting would look new.
        $date = Get-JsonValue $j 'first_published'
        if (-not $date) { $date = Get-JsonValue $j 'updated_at' }
        $out += New-Posting -Source 'Greenhouse' -Company $Src.Company -Title $title `
                    -Location $loc -Url (Get-JsonValue $j 'absolute_url') -ReqId (Get-JsonValue $j 'id') `
                    -Posted (ConvertTo-PostedDate $date) -Content $body
    }
    if ($noTitle -gt 0) { Write-Log "   Greenhouse $($Src.Company): skipped $noTitle row(s) with no title" 'WARN' }
    return $out
}

function ConvertTo-LeverPlace {
    <# Every place of a posting joined with ' | ', with Remote in front for a
       remote workplace that no place already names. Pure. #>
    param([string[]]$Place, [string]$Workplace)
    $places = [System.Collections.Generic.List[string]]::new()
    foreach ($p in $Place) {
        $x = ([string]$p).Trim()
        if ($x -and -not $places.Contains($x)) { $places.Add($x) }
    }
    if ($Workplace -match '(?i)^\s*remote\b' -and -not @($places | Where-Object { $_ -match '(?i)\bremote\b' }).Count) { $places.Insert(0, 'Remote') }
    return ($places -join ' | ')
}

function ConvertFrom-LeverJob {
    <# One job from the postings API as @{ Id; Title; Location; Url; Posted;
       Content; Pay }, or $null for a row with no title. Until 1.23.7 only the
       first place was read, and the closing text and the employer's own pay
       fields were left out. Pay is '' when those fields are blank. Pure. #>
    param($Job)
    $title = [string](Get-JsonValue $Job 'text')
    if ([string]::IsNullOrWhiteSpace($title)) { return $null }
    $cat = Get-JsonValue $Job 'categories'
    $places = @([string](Get-JsonValue $cat 'location')) + @(Get-JsonValue $cat 'allLocations' | ForEach-Object { [string]$_ })

    $body = [string](Get-JsonValue $Job 'descriptionPlain')
    if (-not $body) { $body = Convert-HtmlToText ([string](Get-JsonValue $Job 'description')) }
    foreach ($l in @(Get-JsonValue $Job 'lists')) {
        if ($null -eq $l) { continue }
        $body += "`n`n" + [string](Get-JsonValue $l 'text') + "`n" + (Convert-HtmlToText ([string](Get-JsonValue $l 'content')))
    }
    foreach ($k in 'salaryDescription', 'additional') {
        $x = [string](Get-JsonValue $Job "${k}Plain")
        if (-not $x) { $x = Convert-HtmlToText ([string](Get-JsonValue $Job $k)) }
        if ($x) { $body += "`n`n" + $x }
    }
    $sr = Get-JsonValue $Job 'salaryRange'
    $pay = ''
    if ($sr) { $pay = ConvertTo-ApplicantProPay (Get-JsonValue $sr 'min') (Get-JsonValue $sr 'max') ([string](Get-JsonValue $sr 'interval')) ([string](Get-JsonValue $sr 'currency')) }
    return @{ Id = [string](Get-JsonValue $Job 'id'); Title = $title
              Location = (ConvertTo-LeverPlace $places ([string](Get-JsonValue $Job 'workplaceType')))
              Url = [string](Get-JsonValue $Job 'hostedUrl'); Posted = (Get-JsonValue $Job 'createdAt'); Content = $body; Pay = $pay }
}

function ConvertFrom-LeverBoard {
    <# The rows of a public Lever board. Each has its places as "A / B". Pure. #>
    param([string]$Html, [string]$Token)
    $rows = @()
    foreach ($m in [regex]::Matches([string]$Html, '(?is)data-qa-posting-id="([^"]+)"(.*?)(?=data-qa-posting-id="|\z)')) {
        $id = $m.Groups[1].Value; $row = $m.Groups[2].Value
        $text = { param($Pattern) ((Convert-HtmlToText ([regex]::Match($row, $Pattern).Groups[1].Value)) -replace '\s+', ' ').Trim() }
        $url = "https://jobs.lever.co/$Token/$id"
        $rows += @{ Id = $id; Title = (& $text '(?is)<h5\b[^>]*data-qa="posting-name"[^>]*>(.*?)</h5>')
                    Location = (ConvertTo-LeverPlace ((& $text '(?is)<span\b[^>]*class="[^"]*\blocation\b[^"]*"[^>]*>(.*?)</span>') -split ' / ') (& $text '(?is)<span\b[^>]*class="[^"]*\bworkplaceTypes\b[^"]*"[^>]*>(.*?)</span>'))
                    Url = $url; Posted = ''; Page = $url }
    }
    return $rows
}

function ConvertFrom-LeverPage {
    <# A Lever posting page as @{ Content; Posted; Pay }, or $null. Pure. #>
    param([string]$Html)
    $o = Get-LdPosting $Html
    $body = Convert-HtmlToText ([string](Get-JsonValue $o 'description'))
    if (-not $body) { return $null }
    $sr = [regex]::Match([string]$Html, '(?is)<div\b[^>]*data-qa="salary-range"[^>]*>(.*?)</div>')
    return @{ Content = $body; Posted = (Get-JsonValue $o 'datePosted'); Pay = (Get-PayRange $sr.Groups[1].Value) }
}

function Read-LeverBoard {
    param($Src)
    $rows = @(ConvertFrom-LeverBoard (Get-BoardPage "https://jobs.lever.co/$($Src.Token)" '(?i)(^|\.)lever\.co$' -Once).Html $Src.Token | Where-Object { $_.Title })
    if ($rows.Count -eq 0) { throw 'the page lists no postings' }
    foreach ($x in $rows) { New-BoardPagePosting 'Lever' $Src.Company $x }
}

function Get-LeverJobs {
    param($Src)
    return @(Read-ListOrBoardPage "Lever $($Src.Company)" { Read-LeverList $Src } { Read-LeverBoard $Src })
}

function Read-LeverList {
    param($Src)
    $r = Invoke-Json "https://api.lever.co/v0/postings/$($Src.Token)?mode=json"
    # A reply that is not a job list must not read as a board with no postings.
    if ($r -is [string] -or @($r | Where-Object { $null -ne $_ -and $_.PSObject.Properties.Name -notcontains 'id' }).Count) { throw 'the API answered with no jobs list' }
    $out = @()
    $noTitle = 0
    foreach ($j in @($r)) {
        if ($null -eq $j) { continue }
        $a = ConvertFrom-LeverJob $j
        if ($null -eq $a) { $noTitle++; continue }
        $p = New-Posting -Source 'Lever' -Company $Src.Company -Title $a.Title `
                 -Location $a.Location -Url $a.Url -ReqId $a.Id -Posted $a.Posted -Content $a.Content
        if ($a.Pay) { $p.Pay = $a.Pay }
        $out += $p
    }
    if ($noTitle -gt 0) { Write-Log "   Lever $($Src.Company): skipped $noTitle row(s) with no title" 'WARN' }
    return $out
}

# ---- Ashby ------------------------------------------------------------------
# jobs.ashbyhq.com/<Board>, added 1.17.0. Read through Ashby's public job-board
# API (api.ashbyhq.com/posting-api/job-board/<Board>), which Ashby publishes for
# exactly this use. jobs.ashbyhq.com's robots.txt closes /api/ on that host only,
# and this provider never calls it; api.ashbyhq.com serves no robots.txt rules.
# One call returns every listed posting with its text, so no detail fetch is
# needed. includeCompensation adds the pay band, which many boards keep out of
# the description.

function Get-AshbyBoard {
    <# The board name from a source. Throws on anything that is not a plain name,
       so a bad entry fails loudly. #>
    param($Src)
    $b = ''
    if ($Src.ContainsKey('Board') -and $Src.Board) { $b = ([string]$Src.Board).Trim() }
    if ($b -notmatch '^[A-Za-z0-9._-]{2,80}$') { throw "Ashby Board '$b' is not a board name (letters, digits, '.', '-' and '_')" }
    return $b
}

function Format-AshbyAmount {
    <# A pay figure as $-free text with thousands commas, cents only when present. Pure. #>
    param($Value)
    $d = [decimal]$Value
    $ci = [Globalization.CultureInfo]::InvariantCulture
    if ($d -ne [math]::Floor($d)) { return $d.ToString('#,##0.00', $ci) }
    return $d.ToString('#,##0', $ci)
}

function ConvertFrom-AshbyJob {
    <# One job from the job-board API as @{ Id; Title; Location; Url; Posted;
       Content }, or $null for a row with no title or one marked unlisted.
       Location is the posting's location, its other locations after ' | ', and
       Remote in front for a remote workplace. A USD salary band from the
       compensation block is put at the top of Content as "Pay range: $a - $b
       per year" (or per hour), so the shared pay reader finds it. Pure. #>
    param($Job)
    if ($null -eq $Job) { return $null }
    $title = [string](Get-JsonValue $Job 'title')
    if ([string]::IsNullOrWhiteSpace($title)) { return $null }
    if ((Get-JsonValue $Job 'isListed') -eq $false) { return $null }

    $places = [System.Collections.Generic.List[string]]::new()
    $first = ([string](Get-JsonValue $Job 'location')).Trim()
    if ($first) { $places.Add($first) }
    foreach ($o in @(Get-JsonValue $Job 'secondaryLocations')) {
        if ($null -eq $o) { continue }
        $x = ([string](Get-JsonValue $o 'location')).Trim()
        if ($x -and -not $places.Contains($x)) { $places.Add($x) }
    }
    $wt = [string](Get-JsonValue $Job 'workplaceType')
    $remote = ($wt -eq 'Remote') -or (-not $wt -and (Get-JsonValue $Job 'isRemote') -eq $true)
    if ($remote -and -not @($places | Where-Object { $_ -match '(?i)\bremote\b' }).Count) { $places.Insert(0, 'Remote') }
    $loc = ($places -join ' | ')

    $body = [string](Get-JsonValue $Job 'descriptionPlain')
    if ([string]::IsNullOrWhiteSpace($body)) { $body = Convert-HtmlToText ([string](Get-JsonValue $Job 'descriptionHtml')) }
    $comp = Get-JsonValue $Job 'compensation'
    if ($comp) {
        foreach ($c in @(Get-JsonValue $comp 'summaryComponents')) {
            if ($null -eq $c) { continue }
            if ([string](Get-JsonValue $c 'currencyCode') -ne 'USD') { continue }
            if ([string](Get-JsonValue $c 'compensationType') -ne 'Salary') { continue }
            $lo = Get-JsonValue $c 'minValue'; $hi = Get-JsonValue $c 'maxValue'
            if ($null -eq $lo -or $null -eq $hi) { continue }
            $iv = [string](Get-JsonValue $c 'interval')
            $unit = ''
            if ($iv -match '(?i)HOUR') { $unit = 'per hour' } elseif ($iv -match '(?i)YEAR') { $unit = 'per year' }
            if (-not $unit) { continue }
            $body = 'Pay range: $' + (Format-AshbyAmount $lo) + ' - $' + (Format-AshbyAmount $hi) + " $unit`n`n" + $body
            break
        }
    }

    # PowerShell 7's ConvertFrom-Json turns the ISO time into a DateTime; 5.1
    # leaves it a string. Either way only the UTC date is kept.
    $posted = ''
    $pa = Get-JsonValue $Job 'publishedAt'
    if ($pa -is [datetime]) { $posted = $pa.ToUniversalTime().ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) }
    elseif ([string]$pa -match '^(\d{4}-\d{2}-\d{2})') { $posted = $Matches[1] }
    return @{ Id = [string](Get-JsonValue $Job 'id'); Title = $title.Trim(); Location = $loc
              Url = [string](Get-JsonValue $Job 'jobUrl'); Posted = $posted; Content = $body }
}

function ConvertFrom-AshbyBoard {
    <# The rows of a public Ashby board, or $null when the page holds no job list.
       The names differ from the API's, so each row is put in the API's shape and
       read by the same function. Pure. #>
    param([string]$Html, [string]$Board)
    $t = Get-JsonBlock $Html 'jobPostings'
    if (-not $t) { return $null }
    $list = $t | ConvertFrom-Json
    $rows = @()
    foreach ($x in @($list)) {
        if ($null -eq $x) { continue }
        $url = "https://jobs.ashbyhq.com/$Board/$(Get-JsonValue $x 'id')"
        $a = ConvertFrom-AshbyJob ([pscustomobject]@{
            id = (Get-JsonValue $x 'id'); title = (Get-JsonValue $x 'title'); location = (Get-JsonValue $x 'locationName')
            workplaceType = (Get-JsonValue $x 'workplaceType'); jobUrl = $url
            secondaryLocations = @(Get-JsonValue $x 'secondaryLocations' | ForEach-Object { [pscustomobject]@{ location = (Get-JsonValue $_ 'locationName') } }) })
        if ($null -ne $a) { $a.Page = $url; $rows += $a }
    }
    return @{ Rows = $rows }
}

function ConvertFrom-AshbyPage {
    <# An Ashby posting page as @{ Content; Posted; Pay }, or $null. As with the API,
       only a pay band in US dollars is taken from the pay fields. Pure. #>
    param([string]$Html)
    $o = Get-LdPosting $Html
    $body = Convert-HtmlToText ([string](Get-JsonValue $o 'description'))
    if (-not $body) { return $null }
    $bs = Get-JsonValue $o 'baseSalary'; $v = Get-JsonValue $bs 'value'
    $lo = Get-JsonValue $v 'minValue'; $hi = Get-JsonValue $v 'maxValue'
    $unit = switch -Regex ([string](Get-JsonValue $v 'unitText')) { '(?i)hour' { 'per hour' } '(?i)year' { 'per year' } }
    if ([string](Get-JsonValue $bs 'currency') -eq 'USD' -and $unit -and $null -ne $lo -and $null -ne $hi) {
        $body = 'Pay range: $' + (Format-AshbyAmount $lo) + ' - $' + (Format-AshbyAmount $hi) + " $unit`n`n" + $body
    }
    return @{ Content = $body; Posted = (Get-JsonValue $o 'datePosted'); Pay = '' }
}

function Read-AshbyBoard {
    param($Src)
    $board = Get-AshbyBoard $Src
    $b = ConvertFrom-AshbyBoard (Get-BoardPage "https://jobs.ashbyhq.com/$board" '(?i)(^|\.)ashbyhq\.com$' -Once).Html $board
    if ($null -eq $b) { throw 'the page holds no job list' }
    foreach ($x in $b.Rows) { New-BoardPagePosting 'Ashby' $Src.Company $x }
}

function Get-AshbyJobs {
    param($Src)
    $null = Get-AshbyBoard $Src   # a bad board name fails before anything is read
    return @(Read-ListOrBoardPage "Ashby $($Src.Company)" { Read-AshbyList $Src } { Read-AshbyBoard $Src })
}

function Read-AshbyList {
    param($Src)
    $board = Get-AshbyBoard $Src
    $r = Invoke-Json "https://api.ashbyhq.com/posting-api/job-board/$board`?includeCompensation=true"
    if ($null -eq $r -or $r.PSObject.Properties.Name -notcontains 'jobs') { throw "Ashby $board : the job-board API answered with no jobs list" }
    $out = @()
    $skipped = 0
    foreach ($j in @($r.jobs)) {
        $a = ConvertFrom-AshbyJob $j
        if ($null -eq $a) { $skipped++; continue }
        $out += New-Posting -Source 'Ashby' -Company $Src.Company -Title $a.Title `
                    -Location $a.Location -Url $a.Url -ReqId $a.Id -Posted $a.Posted -Content $a.Content
    }
    if ($skipped -gt 0) { Write-Log "   Ashby $($Src.Company): skipped $skipped row(s) with no title or unlisted" 'WARN' }
    return $out
}

function Get-WorkdayJobs {
    param($Src)
    $base   = "$($Src.WdHost)/wday/cxs/$($Src.Tenant)/$($Src.Site)"
    $out    = @()
    $offset = 0
    $limit  = 20
    $total  = 0          # OUTSIDE the loop -- see the paging note below
    $seenPaths  = @{}
    $skippedNoPath = 0
    $skippedNoTitle = 0
    $stopReason = 'ran out of pages'

    # PAGING, rewritten 2026-09-10. The previous loop declared $total INSIDE the do
    # block and terminated on `$offset -lt $total`, so the moment any single page came
    # back without a usable `total` the whole tenant stopped -- silently, mid-board.
    # That is what produced "exactly 40 postings" from six different tenants, and a
    # logged total=0 alongside 40 collected rows: the FIRST page reported a total, a
    # later page did not, and the loop read the reset value.
    #
    # `total` is now ADVISORY ONLY. Termination is driven by what actually arrived:
    # a short page means the end of the board, and a page that adds no NEW requisition
    # means the tenant is ignoring offset and re-serving page one, which would
    # otherwise spin until the cap.
    do {
        $page = Invoke-Json "$base/jobs" -Method Post -Body @{ appliedFacets = @{}; limit = $limit; offset = $offset; searchText = '' }
        if ($page -and $page.PSObject.Properties.Name -contains 'total') {
            $claimed = [int]$page.total
            if ($claimed -gt $total) { $total = $claimed }
        }
        $postings = @()
        if ($page -and $page.PSObject.Properties.Name -contains 'jobPostings' -and $page.jobPostings) { $postings = @($page.jobPostings) }
        if ($postings.Count -eq 0) { $stopReason = 'empty page'; break }

        $newThisPage = 0
        foreach ($j in $postings) {
            # externalPath is BOTH the dedupe key and the URL. A bare access throws under
            # StrictMode, and on 2026-09-17 a large tenant served a posting with no externalPath
            # roughly 1,700 rows in -- one bad row killed the ENTIRE tenant with
            # "The property 'externalPath' cannot be found on this object."
            # A posting with no path cannot be linked or deduped, so skip the row and
            # keep collecting. Count the skips so this can never be invisible.
            $path = ''
            if ($j.PSObject.Properties.Name -contains 'externalPath' -and $null -ne $j.externalPath) {
                $path = [string]$j.externalPath
            }
            if ([string]::IsNullOrWhiteSpace($path)) { $skippedNoPath++; continue }
            # TITLE GETS THE SAME GUARD, added 2026-11-09. A tenant that had collected
            # ~155 postings cleanly for a week served a first-page row with no title,
            # and the bare $j.title in New-Posting threw and lost the whole tenant.
            $title = [string](Get-JsonValue $j 'title')
            if ([string]::IsNullOrWhiteSpace($title)) { $skippedNoTitle++; continue }
            $loc = ''
            $lt = Get-JsonValue $j 'locationsText'
            if ($null -ne $lt) { $loc = [string]$lt }
            # One large health-system tenant returns an EMPTY locationsText on all 1,454
            # of its reqs, so the
            # location screen never ran for them at all and clinical roles in out-of-scope
            # cities sailed through. The location is in the URL: /job/<City>-<State>/<slug>_<ReqId>.
            # Recover it from there whenever the field itself is blank.
            if ([string]::IsNullOrWhiteSpace($loc)) {
                $segs = @($path -split '/' | Where-Object { $_ -ne '' })
                $ji = [array]::IndexOf($segs, 'job')
                if ($ji -ge 0 -and $segs.Count -gt ($ji + 1)) {
                    $loc = ($segs[$ji + 1] -replace '-', ' ').Trim()
                }
            }
            # bulletFields IS NOT ALWAYS THE REQUISITION ID. Added 2026-09-25.
            #
            # On a multi-location req a tenant can put the additional-locations list in the
            # first bullet. Taking bulletFields[0] on faith wrote that list into ReqId and
            # left locationsText holding the primary city alone: an employer posted to
            # twelve cities INCLUDING ONE IN SCOPE and the req was screened on New York.
            # Second time that employer's location list has gone missing -- the first was
            # a WebFetch summary that dropped the state pay band and 12 of 13 locations.
            #
            # Take the first bullet that actually looks like an id, and fold the ones that
            # look like places back into the location string so the multi-location branch of
            # Test-LocationMatch can see them. Bullets that are neither are dropped.
            $req = $path
            if ($j.PSObject.Properties.Name -contains 'bulletFields' -and $j.bulletFields) {
                $mapped = Resolve-WorkdayBullets @($j.bulletFields) $loc
                if (-not [string]::IsNullOrWhiteSpace($mapped.ReqId)) { $req = $mapped.ReqId }
                $loc = $mapped.Location
            }
            $posted = [string](Get-JsonValue $j 'postedOn')
            if ($seenPaths.ContainsKey($path)) { continue }
            $seenPaths[$path] = $true
            $newThisPage++
            # PUBLIC URL SHAPE DIFFERS BY WORKDAY HOSTING MODEL, and getting it wrong ships a
            # dead link on every card. A dedicated tenant host (<tenant>.wdN.myworkdayjobs.com)
            # serves /<Site>/job/... , but the SHARED host (wdN.myworkdaysite.com, which some
            # universities use) serves /recruiting/<tenant>/<site-lowercase>/job/... and 404s
            # to a maintenance page otherwise. Found 2026-09-18 when every card from one such
            # tenant turned out to be unclickable.
            if ($Src.WdHost -match 'myworkdaysite\.com') {
                $publicUrl = "$($Src.WdHost)/recruiting/$($Src.Tenant.ToLower())/$($Src.Site.ToLower())" + $path
            } else {
                $publicUrl = "$($Src.WdHost)/$($Src.Site)" + $path
            }
            $out += New-Posting -Source 'Workday' -Company $Src.Company -Title $title `
                        -Location $loc -Url $publicUrl `
                        -ReqId $req -Posted $posted -Content '' |
                    Add-Member -NotePropertyName DetailPath -NotePropertyValue "$base$path" -PassThru
        }

        if ($newThisPage -eq 0) { $stopReason = 'tenant ignoring offset -- page repeated'; break }

        $offset += $limit
        Write-Host '.' -NoNewline -ForegroundColor DarkGray
        Start-Sleep -Milliseconds $script:Throttle

        if ($postings.Count -lt $limit)      { $stopReason = 'short page -- end of board'; break }
        if ($offset -ge $WorkdayMaxPostings) { $stopReason = "hit the $WorkdayMaxPostings safety cap"; break }
    } while ($true)
    if ($offset -gt $limit) { Write-Host '' }

    # Claimed vs collected, so under-collection can never be invisible again.
    $msg = "   Workday $($Src.Company): collected $($out.Count), stopped because $stopReason"
    if ($total -gt 0) { $msg += "; board claims total=$total" }
    if ($skippedNoPath -gt 0) { $msg += "; skipped $skippedNoPath with no externalPath" }
    if ($skippedNoTitle -gt 0) { $msg += "; skipped $skippedNoTitle with no title" }
    Write-Log $msg
    # Warn only on rows that are really missing. Rows skipped above are already
    # counted on the line before, and warning on them too made the warning noise
    # on every large tenant (2026-11-09: three tenants, every gap = skipped rows).
    $missing = Get-WorkdayShortfall -Claimed $total -Collected $out.Count -Skipped ($skippedNoPath + $skippedNoTitle)
    if ($missing -gt 0) {
        Write-Log ("   UNDER-COLLECTED $($Src.Company): board claims $total, collected $($out.Count), skipped $($skippedNoPath + $skippedNoTitle), so $missing missing") 'WARN'
    }
    return $out
}

function Get-WorkdayShortfall {
    <# Rows the board claimed that were neither collected nor deliberately skipped. #>
    param([int]$Claimed, [int]$Collected, [int]$Skipped)
    if ($Claimed -le 0) { return 0 }
    return [math]::Max(0, $Claimed - $Collected - $Skipped)
}

function Add-WorkdayDetail {
    param($Posting)
    try {
        $d = Invoke-Json $Posting.DetailPath
        $html = ''
        if ($d.jobPostingInfo -and $d.jobPostingInfo.PSObject.Properties.Name -contains 'jobDescription') {
            $html = $d.jobPostingInfo.jobDescription
        }
        $Posting.Content      = Convert-HtmlToText $html
        $Posting.Pay          = Get-PayRange $Posting.Content
        $Posting.Degree       = Get-DegreeFlag $Posting.Content
        $Posting.NeedsLicence = [bool](Test-LicenceRequired $Posting.Content)
    } catch {
        Write-Log "  detail fetch failed for $($Posting.Company) / $($Posting.Title): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

function Get-AdpHost {
    <# ADP serves WorkforceNow careers on two hosts. Most employers answer on
       workforcenow.adp.com; some live on workforcenow.cloud.adp.com, and the
       plain host gives them a 404 (seen 2026-11-19). AdpHost on the source
       picks the host. Anything that is not one of the two is refused, so a
       typo can't send requests somewhere else. #>
    param($Src)
    $h = 'https://workforcenow.adp.com'
    if ($Src.ContainsKey('AdpHost') -and $Src.AdpHost) {
        $h = ([string]$Src.AdpHost).Trim().TrimEnd('/').ToLower()
        if ($h -notmatch '^https?://') { $h = "https://$h" }
        if ($h -notmatch '^https://workforcenow(\.cloud)?\.adp\.com$') {
            throw "AdpHost '$($Src.AdpHost)' is not an ADP WorkforceNow host (workforcenow.adp.com or workforcenow.cloud.adp.com)"
        }
    }
    return $h
}

function Get-AdpOtherHost {
    param([string]$AdpHost)
    if ($AdpHost -like '*.cloud.adp.com') { return 'https://workforcenow.adp.com' }
    return 'https://workforcenow.cloud.adp.com'
}

function Get-AdpJobs {
    param($Src)
    # A MyJobs career site (myjobs.adp.com/<name>) is a different product with its own reader.
    if ($Src.ContainsKey('MyJobs') -and $Src.MyJobs) { return @(Get-AdpMyJobs $Src) }
    $adpHost = Get-AdpHost $Src
    $path = '/mascsr/default/careercenter/public/events/staffing/v1/job-requisitions'
    $qs   = "cid=$($Src.Cid)&ccId=$($Src.CcId)&lang=en_US"
    $out  = @()
    $ids  = @{}
    $skip = 0
    $page = 0
    while ($page -lt 20) {
        $page++
        $tail = '?' + $qs + '&$top=50&$skip=' + $skip
        try {
            $resp = Invoke-Json ($adpHost + $path + $tail)
        } catch {
            # Failover: a 404 on the first page usually means the employer is on
            # the other ADP host. Try it once, and say which host answered.
            if ($page -ne 1 -or -not (Test-HttpNotFound $_)) { throw }
            $alt = Get-AdpOtherHost $adpHost
            Write-Log "ADP $($Src.Company): $adpHost returned 404, trying $alt" 'INFO'
            $resp = Invoke-Json ($alt + $path + $tail)
            Write-Log "ADP $($Src.Company): answered on $alt -- set AdpHost='$alt' on this source" 'WARN'
            $adpHost = $alt
        }
        $reqs = @()
        if ($resp.PSObject.Properties.Name -contains 'jobRequisitions' -and $resp.jobRequisitions) {
            $reqs = @($resp.jobRequisitions)
        }
        if ($reqs.Count -eq 0) { break }
        $added = 0
        foreach ($j in $reqs) {
            $ext = ''
            if ($j.PSObject.Properties.Name -contains 'customFieldGroup' -and $j.customFieldGroup -and
                $j.customFieldGroup.PSObject.Properties.Name -contains 'stringFields' -and
                $j.customFieldGroup.stringFields) {
                $sf = @($j.customFieldGroup.stringFields)
                if ($sf.Count -gt 0 -and $sf[0].PSObject.Properties.Name -contains 'stringValue') {
                    $ext = "$($sf[0].stringValue)"
                }
            }
            if (-not $ext -or $ids.ContainsKey($ext)) { continue }
            $ids[$ext] = $true
            $added++

            $loc = ''
            $rl  = @()
            if ($j.PSObject.Properties.Name -contains 'requisitionLocations' -and $j.requisitionLocations) {
                $rl = @($j.requisitionLocations)
            }
            if ($rl.Count -gt 0 -and $rl[0].PSObject.Properties.Name -contains 'address' -and $rl[0].address) {
                $addr  = $rl[0].address
                $parts = @()
                if ($addr.PSObject.Properties.Name -contains 'cityName' -and $addr.cityName) { $parts += $addr.cityName }
                if ($addr.PSObject.Properties.Name -contains 'countrySubdivisionLevel1' -and
                    $addr.countrySubdivisionLevel1) { $parts += $addr.countrySubdivisionLevel1.codeValue }
                $loc = ($parts | Where-Object { $_ }) -join ', '
            }
            $reqNo = $ext
            if ($j.PSObject.Properties.Name -contains 'clientRequisitionID' -and $j.clientRequisitionID) {
                $reqNo = "$($j.clientRequisitionID)"
            }
            $posted = ''
            if ($j.PSObject.Properties.Name -contains 'postDate') { $posted = ConvertTo-PostedDate $j.postDate }
            $title = ''
            if ($j.PSObject.Properties.Name -contains 'requisitionTitle') { $title = $j.requisitionTitle }
            if (-not $title) { continue }
            $url = "$adpHost/mascsr/default/mdf/recruitment/recruitment.html?$qs&jobId=$ext"

            $out += New-Posting -Source 'ADP' -Company $Src.Company -Title $title `
                        -Location $loc -Url $url -ReqId $reqNo -Posted $posted -Content '' |
                    Add-Member -NotePropertyName DetailPath -NotePropertyValue ("$adpHost$path/$ext" + "?" + $qs) -PassThru
        }
        # the server caps the page size itself; stop when a page brings nothing new
        if ($added -eq 0) { break }
        $skip += $reqs.Count
        Write-Host '.' -NoNewline -ForegroundColor DarkGray
        Start-Sleep -Milliseconds $script:Throttle
    }
    if ($page -gt 1) { Write-Host '' }
    return $out
}

function Add-AdpDetail {
    param($Posting)
    try {
        $d = Invoke-Json $Posting.DetailPath
        if ($d.PSObject.Properties.Name -contains 'jobRequisitions' -and $d.jobRequisitions) {
            $d = @($d.jobRequisitions)[0]
        }
        $html = ''
        if ($d.PSObject.Properties.Name -contains 'requisitionDescription') { $html = $d.requisitionDescription }
        $Posting.Content      = Convert-HtmlToText $html
        $Posting.Pay          = Get-PayRange $Posting.Content
        $Posting.Degree       = Get-DegreeFlag $Posting.Content
        $Posting.NeedsLicence = [bool](Test-LicenceRequired $Posting.Content)

        # ADP publishes the range as structured data, which beats parsing it out of prose
        if (-not $Posting.Pay -and $d.PSObject.Properties.Name -contains 'payGradeRange' -and $d.payGradeRange) {
            $mn = $null; $mx = $null
            if ($d.payGradeRange.PSObject.Properties.Name -contains 'minimumRate' -and $d.payGradeRange.minimumRate) {
                if ($d.payGradeRange.minimumRate.PSObject.Properties.Name -contains 'amountValue') {
                    $mn = $d.payGradeRange.minimumRate.amountValue
                }
            }
            if ($d.payGradeRange.PSObject.Properties.Name -contains 'maximumRate' -and $d.payGradeRange.maximumRate) {
                if ($d.payGradeRange.maximumRate.PSObject.Properties.Name -contains 'amountValue') {
                    $mx = $d.payGradeRange.maximumRate.amountValue
                }
            }
            if ($mn -and $mx) { $Posting.Pay = ('${0:N0} - ${1:N0}' -f [double]$mn, [double]$mx) }
        }
    } catch {
        Write-Log "  detail fetch failed for $($Posting.Company) / $($Posting.Title): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

function Get-AdpMyJobsTenant {
    <# The career-site name in myjobs.adp.com/<name>/cx. Letters, digits, - and _
       only, so a typo can't point the requests at another host or path. #>
    param($Src)
    $t = ([string]$Src.MyJobs).Trim()
    if ($t -notmatch '^[A-Za-z0-9_-]{2,64}$') {
        throw "MyJobs '$($Src.MyJobs)' is not a myjobs.adp.com career-site name (the part after myjobs.adp.com/)"
    }
    return $t.ToLower()
}

function ConvertFrom-AdpMyJobsRequisition {
    <# One row of the MyJobs job list as a posting. The list carries the full
       description and qualifications, so no detail call is needed. reqId is
       ADP's own id, unique across employers; clientRequisitionID is the
       employer's number and can repeat between employers, so it isn't the key.
       A place is "City, ST" in the United States and "City, Country" elsewhere,
       and several are joined with " | ", which the location screen knows as a
       multi-place posting. Some employers leave postingDate out. #>
    param($Req, [string]$Company, [string]$Tenant)
    $id = [string](Get-JsonValue $Req 'reqId')
    $title = [string](Get-JsonValue $Req 'publishedJobTitle')
    if (-not $title) { $title = [string](Get-JsonValue $Req 'jobTitle') }
    if (-not $id -or -not $title) { return $null }
    $places = @()
    foreach ($l in @(Get-JsonValue $Req 'requisitionLocations')) {
        $a = Get-JsonValue $l 'address'
        if ($null -eq $a) { continue }
        $country = Get-JsonValue $a 'country'
        $area = if ([string](Get-JsonValue $country 'codeValue') -in @('', 'US', 'USA')) { [string](Get-JsonValue (Get-JsonValue $a 'countrySubdivisionLevel1') 'codeValue') }
                else { @([string](Get-JsonValue $country 'longName'), [string](Get-JsonValue $country 'codeValue')) | Where-Object { $_ } | Select-Object -First 1 }
        # @() around the whole pipeline: a single part would otherwise come back as a
        # string with no Count, which stopped the employer (1.23.4).
        $parts = @(@([string](Get-JsonValue $a 'cityName'), $area) | Where-Object { $_ })
        if ($parts.Count) { $places += ($parts -join ', ') }
    }
    $loc = (@($places | Select-Object -Unique) -join ' | ')
    $html = ([string](Get-JsonValue $Req 'jobDescription')) + "`n" + ([string](Get-JsonValue $Req 'jobQualifications'))
    $text = Convert-HtmlToText $html
    $url = "https://myjobs.adp.com/$Tenant/cx/job-details?reqId=$id"
    return New-Posting -Source 'ADP' -Company $Company -Title $title -Location $loc -Url $url `
                -ReqId $id -Posted (ConvertTo-PostedDate (Get-JsonValue $Req 'postingDate')) -Content $text
}

function Get-AdpMyJobs {
    <# ADP's other careers product, myjobs.adp.com/<name>/cx (ADP Recruiting
       Management), added 1.13.0. Two calls, both public and allowed by
       robots.txt on 2026-11-21:
         1. myjobs.adp.com/public/staffing/v1/career-site/<name> -- the site's
            settings, including a myJobsToken that names the employer;
         2. my.adp.com/.../job-requisitions/apply-custom-filters with that token
            in a myjobstoken header -- the job list, paged with $top/$skip, with
            the total in count.
       The token is read fresh on every run and never logged. #>
    param($Src)
    $tenant = Get-AdpMyJobsTenant $Src
    $site = Invoke-Json -Uri "https://myjobs.adp.com/public/staffing/v1/career-site/$tenant" -Label "$($Src.Company) MyJobs site"
    $token = [string](Get-JsonValue $site 'myJobsToken')
    if (-not $token) { throw "the MyJobs site '$tenant' gave no myJobsToken -- check the name, or the site may be closed" }
    $h = @{ Accept = 'application/json'; myjobstoken = $token }
    $sel = 'reqId,jobTitle,publishedJobTitle,jobDescription,jobQualifications,clientRequisitionID,postingDate,requisitionLocations'
    $base = 'https://my.adp.com/myadp_prefix/mycareer/public/staffing/v1/job-requisitions/apply-custom-filters'
    $top = 100
    $out = @()
    $ids = @{}
    $skip = 0
    $total = $null
    $page = 0
    while ($page -lt 100) {
        $page++
        $r = Invoke-Json -Uri ($base + '?$select=' + $sel + '&$top=' + $top + '&$skip=' + $skip + '&$filter=&tz=UTC') -Headers $h -Label "$($Src.Company) MyJobs list"
        if ($null -eq $total) { $total = Get-JsonValue $r 'count' }
        $reqs = @(Get-JsonValue $r 'jobRequisitions' | Where-Object { $null -ne $_ })
        if ($reqs.Count -eq 0) { break }
        $added = 0
        foreach ($j in $reqs) {
            $p = ConvertFrom-AdpMyJobsRequisition $j $Src.Company $tenant
            if ($null -eq $p -or $ids.ContainsKey($p.ReqId)) { continue }
            $ids[$p.ReqId] = $true
            $out += $p
            $added++
        }
        $skip += $reqs.Count
        if ($added -eq 0 -or ($null -ne $total -and $skip -ge [int]$total)) { break }
        Write-Host '.' -NoNewline -ForegroundColor DarkGray
        Start-Sleep -Milliseconds $script:Throttle
    }
    if ($page -gt 1) { Write-Host '' }
    if ($null -ne $total -and [int]$total -gt $out.Count) {
        Write-Log ("   ADP MyJobs {0}: the site says {1} postings but the list gave {2}" -f $Src.Company, $total, $out.Count) 'WARN'
    }
    return $out
}

function Get-IcimsSitemapUrl {
    <# Only enumerate a sitemap the site itself advertises. robots.txt is the site's own
       statement of what it will serve; if it will not serve that, or advertises nothing,
       we skip rather than probe. #>
    param($Src)
    $robots = $null
    try { $robots = Invoke-Html "$($Src.BaseUrl)/robots.txt" }
    catch {
        Write-Log "  robots.txt unreachable for $($Src.Company): $($_.Exception.Message) -- skipping" 'WARN'
        return $null
    }
    if ($robots -match '(?im)^\s*Disallow:\s*/\s*$') {
        Write-Log "  $($Src.Company) robots.txt disallows everything -- skipping" 'WARN'
        return $null
    }
    $m = [regex]::Match($robots, '(?im)^\s*Sitemap:\s*(\S+)\s*$')
    if (-not $m.Success) {
        Write-Log "  $($Src.Company) advertises no sitemap in robots.txt -- skipping" 'WARN'
        return $null
    }
    return $m.Groups[1].Value
}

function Repair-TitleCase {
    <# ToTitleCase turns IT into It and III into Iii. Put the acronyms back. #>
    param([string]$Title)
    $acr = 'IT','HR','QA','QE','SME','II','III','IV','VI','AI','ML','SQL','AWS','GCP','ERP','CRM',
           'API','UI','UX','VP','US','EMEA','APAC','PC','EDI','GIS','HVAC','RN','CNC','SAP','O365','M365'
    foreach ($a in $acr) {
        $Title = [regex]::Replace($Title, "(?i)\b$a\b", $a)
    }
    return $Title
}

function Get-IcimsJobs {
    param($Src)
    $out = @()
    $sitemap = Get-IcimsSitemapUrl $Src
    if (-not $sitemap) { return $out }
    $raw = $null
    try { $raw = Invoke-Html $sitemap }
    catch {
        Write-Log "  sitemap unreachable for $($Src.Company): $($_.Exception.Message)" 'WARN'
        return $out
    }
    $doc = $null
    try { $doc = [xml]$raw } catch {
        Write-Log "  sitemap did not parse as XML for $($Src.Company)" 'WARN'
        return $out
    }
    $urls = @()
    if ($doc.PSObject.Properties.Name -contains 'urlset' -and $doc.urlset -and
        $doc.urlset.PSObject.Properties.Name -contains 'url' -and $doc.urlset.url) {
        $urls = @($doc.urlset.url)
    }
    foreach ($u in $urls) {
        $loc = "$($u.loc)"
        if ($loc -notmatch '/jobs/(\d+)/([^/]+)/job') { continue }
        $id   = $Matches[1]
        $slug = $Matches[2]
        # the slug is percent-encoded -- %26 for &, %2C for , -- and screening on the
        # encoded form silently mis-matches titles, so decode BEFORE anything reads it
        $slug = [System.Uri]::UnescapeDataString($slug)
        $title = ((($slug -replace '-+', ' ')).Trim())
        if (-not $title) { continue }
        $title = Repair-TitleCase ((Get-Culture).TextInfo.ToTitleCase($title))
        $posted = ''
        if ($u.PSObject.Properties.Name -contains 'lastmod') { $posted = "$($u.lastmod)" }
        # Location is left blank on purpose: it is not in the sitemap, and a blank
        # location passes the cheap screen so the posting reaches the detail fetch,
        # where the real location is read and the re-screen applies it.
        $out += New-Posting -Source 'iCIMS' -Company $Src.Company -Title $title `
                    -Location '' -Url $loc -ReqId $id -Posted $posted -Content '' |
                Add-Member -NotePropertyName DetailPath -NotePropertyValue ($loc + '?in_iframe=1') -PassThru
    }
    Start-Sleep -Milliseconds $script:Throttle
    return $out
}

function Get-IcimsForeignLocation {
    <# iCIMS writes a posting's place under a "Job Locations" label as CC-City or
       CC-ST-City. Only US-ST-City was read, so a non-US posting kept a blank
       Location and passed the location screen as "not stated" (1.17.1: a support
       role at UK-London reached the candidates). Returns "City, Country" for a
       non-US code so LocationExclude can name the country, or '' when there is no
       label, the code is US, or the value is a stub. An unknown code keeps the bare
       code, which still names a place, so the posting falls to the scope check. #>
    param([string]$Text)
    if ($Text -notmatch '(?m)\bJob Locations?[ \t]*\r?\n(?:[ \t]*\r?\n)*[ \t]*([A-Z]{2})-(?:([A-Z]{2,3})-)?([^\r\n|]{2,60}?)[ \t]*(?:\|[^\r\n]*)?\r?$') { return '' }
    $code  = $Matches[1]
    $place = $Matches[3].Trim()
    if ($code -eq 'US' -or -not ($place -match '[A-Za-z]')) { return '' }
    $names = @{
        'UK'='United Kingdom'; 'GB'='United Kingdom'; 'IE'='Ireland'; 'CA'='Canada'; 'MX'='Mexico'
        'IN'='India'; 'PH'='Philippines'; 'SG'='Singapore'; 'AU'='Australia'; 'NZ'='New Zealand'
        'DE'='Germany'; 'FR'='France'; 'ES'='Spain'; 'PT'='Portugal'; 'IT'='Italy'; 'NL'='Netherlands'
        'BE'='Belgium'; 'CH'='Switzerland'; 'AT'='Austria'; 'PL'='Poland'; 'RO'='Romania'; 'CZ'='Czech Republic'
        'SE'='Sweden'; 'NO'='Norway'; 'DK'='Denmark'; 'FI'='Finland'; 'IL'='Israel'; 'AE'='United Arab Emirates'
        'JP'='Japan'; 'CN'='China'; 'HK'='Hong Kong'; 'KR'='Korea'; 'TW'='Taiwan'; 'MY'='Malaysia'
        'BR'='Brazil'; 'CO'='Colombia'; 'CR'='Costa Rica'; 'AR'='Argentina'; 'CL'='Chile'; 'UY'='Uruguay'; 'ZA'='South Africa'
    }
    $country = if ($names.ContainsKey($code)) { $names[$code] } else { $code }
    return "$place, $country"
}

function Add-IcimsDetail {
    param($Posting)
    try {
        $text = Convert-HtmlToText (Invoke-Html $Posting.DetailPath)
        $Posting.Content = $text
        # iCIMS renders locations either as "US-TX-Austin" or as "Austin, Texas".
        # If neither matches, the location stays blank and the posting survives the screen
        # for a human to judge -- a wrongly screened lead costs more than a wrongly kept one.
        # Any US state or DC, by name or two-letter code -- this list once named five
        # western states only, which left iCIMS locations elsewhere unparsed.
        $usState = 'Alabama|Alaska|Arizona|Arkansas|California|Colorado|Connecticut|Delaware|' +
                   'District of Columbia|Florida|Georgia|Hawaii|Idaho|Illinois|Indiana|Iowa|' +
                   'Kansas|Kentucky|Louisiana|Maine|Maryland|Massachusetts|Michigan|Minnesota|' +
                   'Mississippi|Missouri|Montana|Nebraska|Nevada|New Hampshire|New Jersey|' +
                   'New Mexico|New York|North Carolina|North Dakota|Ohio|Oklahoma|Oregon|' +
                   'Pennsylvania|Rhode Island|South Carolina|South Dakota|Tennessee|Texas|Utah|' +
                   'Vermont|Virginia|Washington|West Virginia|Wisconsin|Wyoming|' +
                   'AL|AK|AZ|AR|CA|CO|CT|DE|DC|FL|GA|HI|ID|IL|IN|IA|KS|KY|LA|ME|MD|MA|MI|MN|' +
                   'MS|MO|MT|NE|NV|NH|NJ|NM|NY|NC|ND|OH|OK|OR|PA|RI|SC|SD|TN|TX|UT|VT|VA|WA|' +
                   'WV|WI|WY'
        $foreign = Get-IcimsForeignLocation $text
        if ($text -match 'US-([A-Z]{2})-([A-Za-z .''\-]+)') {
            $Posting.Location = "$($Matches[2].Trim()), $($Matches[1])"
        } elseif ($foreign) {
            # a non-US code under "Job Locations" (UK-London, CA-ON-Toronto)
            $Posting.Location = $foreign
        } elseif ($text -match "(?m)^\s*([A-Z][A-Za-z .'\-]{2,30}),\s*($usState)\s*$") {
            $Posting.Location = "$($Matches[1].Trim()), $($Matches[2])"
        } elseif ($text -match '(?ms)^\s*Location\s*\r?\n\s*([^\r\n]{2,60}?)\s*$') {
            # iCIMS renders a bare "Location" label with the value on the next line --
            # this is what catches "Remote" and "Downtown, Austin"
            $Posting.Location = $Matches[1].Trim()
        }
        $Posting.Pay          = Get-PayRange $text
        $Posting.Degree       = Get-DegreeFlag $text
        $Posting.NeedsLicence = [bool](Test-LicenceRequired $text)
    } catch {
        Write-Log "  detail fetch failed for $($Posting.Company) / $($Posting.Title): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}


function Get-UltiProJobs {
    param($Src)
    # UKG/UltiPro. The search endpoint is a POST and pages on Skip. Termination follows the
    # same rule the Workday paging bug taught us: totalCount is ADVISORY ONLY. We stop on a
    # short page, on a page that adds no new requisition, or at a hard safety cap -- never
    # on a server-reported total, because a single page omitting it must not end the board.
    # The HOST is per-tenant, not constant. UKG spreads job boards across
    # recruiting.ultipro.com, recruiting2.ultipro.com and numbered siblings; the path shape
    # is identical on all of them. This is the same trap as the Workday two-URL-shape bug
    # fixed 2026-09-17, so it gets the same treatment -- a per-source field with a default,
    # never a hardcoded host. Confirmed live 2026-09-19 against a tenant on the
    # recruiting2 host, which returned 43 opportunities from the identical
    # LoadSearchResults POST.
    $ukgHost = 'https://recruiting.ultipro.com'
    if ($Src.ContainsKey('UkgHost') -and $Src.UkgHost) { $ukgHost = [string]$Src.UkgHost }
    $base = "$ukgHost/$($Src.Tenant)/JobBoard/$($Src.BoardId)"
    $uri  = "$base/JobBoardView/LoadSearchResults"
    $out  = @()
    $seenIds = @{}
    $skip = 0
    $page = 200
    $cap  = 1000
    $advisedTotal = 0
    $stopReason = 'ran out of pages'

    while ($true) {
        $body = @{ opportunitySearch = @{
            Top = $page; Skip = $skip; QueryString = ''
            OrderBy = @(); Filters = @()
        } }
        $r = Invoke-Json -Uri $uri -Method 'Post' -Body $body -Label "$($Src.Company) UltiPro search"

        $batch = @()
        if ($r -and $r.PSObject.Properties.Name -contains 'opportunities' -and $r.opportunities) {
            $batch = @($r.opportunities)
        }
        if ($r -and $r.PSObject.Properties.Name -contains 'totalCount' -and $r.totalCount) {
            $advisedTotal = [int]$r.totalCount
        }
        if ($batch.Count -eq 0) { break }

        $newThisPage = 0
        foreach ($j in $batch) {
            $id = ''
            if ($j.PSObject.Properties.Name -contains 'Id' -and $j.Id) { $id = [string]$j.Id }
            if (-not $id) { continue }
            if ($seenIds.ContainsKey($id)) { continue }
            $seenIds[$id] = $true
            $newThisPage++

            $title = ''
            if ($j.PSObject.Properties.Name -contains 'Title' -and $j.Title) { $title = [string]$j.Title }

            $req = $id
            if ($j.PSObject.Properties.Name -contains 'RequisitionNumber' -and $j.RequisitionNumber) {
                $req = [string]$j.RequisitionNumber
            }

            $posted = ''
            if ($j.PSObject.Properties.Name -contains 'PostedDate' -and $j.PostedDate) {
                $posted = ConvertTo-PostedDate $j.PostedDate
            }

            # Locations is an array of objects; prefer "City, ST" and fall back to the
            # tenant's own label. Several offices on one req is normal -- keep them all so
            # the location screen sees every city rather than only the first.
            $locs = @()
            if ($j.PSObject.Properties.Name -contains 'Locations' -and $j.Locations) {
                foreach ($L in @($j.Locations)) {
                    $city = ''; $st = ''
                    if ($L.PSObject.Properties.Name -contains 'Address' -and $L.Address) {
                        if ($L.Address.PSObject.Properties.Name -contains 'City' -and $L.Address.City) {
                            $city = [string]$L.Address.City
                        }
                        if ($L.Address.PSObject.Properties.Name -contains 'State' -and $L.Address.State -and
                            $L.Address.State.PSObject.Properties.Name -contains 'Code' -and $L.Address.State.Code) {
                            $st = [string]$L.Address.State.Code
                        }
                    }
                    $one = ''
                    if ($city -and $st) { $one = "$city, $st" }
                    elseif ($city)      { $one = $city }
                    elseif ($L.PSObject.Properties.Name -contains 'LocalizedDescription' -and $L.LocalizedDescription) {
                        $one = [string]$L.LocalizedDescription
                    }
                    if ($one -and ($locs -notcontains $one)) { $locs += $one }
                }
            }
            $loc = ($locs -join ' | ')

            # Content is deliberately left EMPTY so the detail pass picks this up --
            # BriefDescription is a teaser and screening on it would be screening on nothing.
            $url = "$base/OpportunityDetail?opportunityId=$id"
            $out += (New-Posting -Source 'UltiPro' -Company $Src.Company -Title $title `
                        -Location $loc -Url $url -ReqId $req -Posted $posted -Content '' |
                     Add-Member -NotePropertyName DetailPath -NotePropertyValue $url -PassThru)
        }

        if ($batch.Count -lt $page) { $stopReason = 'short page'; break }
        if ($newThisPage -eq 0)     { $stopReason = 'page repeated -- tenant ignoring Skip'; break }
        $skip += $page
        if ($out.Count -ge $cap)    { $stopReason = "safety cap $cap reached"; break }
        Start-Sleep -Milliseconds $script:Throttle
    }

    Write-Log ("   UltiPro {0}: {1} collected (advised total {2}) -- {3}" -f `
               $Src.Company, $out.Count, $advisedTotal, $stopReason)
    return $out
}

function Add-UltiProDetail {
    param($Posting)
    try {
        # There is no JSON detail endpoint -- both LoadOpportunity and LoadOpportunityDetail
        # return 404. The OpportunityDetail page embeds the whole opportunity as a JSON
        # literal, and "Description" appears exactly once as a key, so pulling that one
        # value out is safer than trying to brace-match the whole object.
        $html = Invoke-Html $Posting.DetailPath
        $m = [regex]::Match($html, '"Description":"((?:[^"\\]|\\.)*)"')
        $text = ''
        if ($m.Success) {
            # Re-wrap as a JSON string so ConvertFrom-Json does the unescaping -- \u, \", \n
            # and the rest -- rather than hand-rolling a replace chain that gets it wrong.
            $decoded = ('"' + $m.Groups[1].Value + '"') | ConvertFrom-Json
            $text = Convert-HtmlToText $decoded
        } else {
            Write-Log "  no Description found in UltiPro detail for $($Posting.Company) / $($Posting.Title)" 'WARN'
        }
        $Posting.Content      = $text
        $Posting.Pay          = Get-PayRange $text
        $Posting.Degree       = Get-DegreeFlag $text
        $Posting.NeedsLicence = [bool](Test-LicenceRequired $text)
    } catch {
        Write-Log "  detail fetch failed for $($Posting.Company) / $($Posting.Title): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

function Get-MicrosoftQuery {
    <# Reads one query/location pair from row StartAt until MaxPerQuery or the end
       of the results. Returns Rows, Collected (rows read, counting StartAt) and
       Failed with the Error text when a request gave up. Split out of
       Get-MicrosoftJobs in 1.8.1 so a query that ran out of 429 retries can be
       picked up again later in the run from the row where it stopped. #>
    param([string]$Query, [string]$Location, [int]$StartAt = 0, [hashtable]$Seen)
    $base      = 'https://apply.careers.microsoft.com'
    $rows      = @()
    $at        = $StartAt   # a separate name: $startAt would BE the parameter (names ignore case)
    $lastFirst = ''
    $failed    = $false
    $err       = ''
    Write-Host "   query '$Query'" -NoNewline -ForegroundColor DarkGray
    do {
        $uri = "$base/api/pcsx/search?domain=microsoft.com" +
               "&query=$([uri]::EscapeDataString($Query))" +
               "&location=$([uri]::EscapeDataString($Location))" +
               "&start=$at"
        try { $r = Invoke-Json $uri }
        catch {
            Write-Host ''
            $failed = $true
            $err    = $_.Exception.Message
            break
        }

        $positions = @()
        $data = Get-JsonValue $r 'data'
        $pos  = Get-JsonValue $data 'positions'
        if ($pos) { $positions = @($pos) }
        if ($positions.Count -eq 0) { break }
        Write-Host '.' -NoNewline -ForegroundColor DarkGray

        # If 'start' is being ignored we will keep receiving the same first row. Stop.
        $thisFirst = [string](Get-JsonValue $positions[0] 'id')
        if ($thisFirst -eq $lastFirst) {
            Write-Host ''
            Write-Log "  Microsoft '$Query': paging is not advancing (start ignored) -- stopping this query" 'WARN'
            break
        }
        $lastFirst = $thisFirst

        foreach ($j in $positions) {
            $posId = [string](Get-JsonValue $j 'id')
            $id = [string](Get-JsonValue $j 'atsJobId')
            if (-not $id) { $id = $posId }
            if (-not $id) { continue }
            if ($Seen.ContainsKey($id)) { continue }
            $Seen[$id] = $true

            $locText = ''
            if ($j.PSObject.Properties.Name -contains 'standardizedLocations' -and $j.standardizedLocations) {
                $locText = (@($j.standardizedLocations) -join '; ')
            } elseif ($j.PSObject.Properties.Name -contains 'locations' -and $j.locations) {
                $locText = (@($j.locations) -join '; ')
            }

            $posted = ''
            if ($j.PSObject.Properties.Name -contains 'postedTs' -and $j.postedTs) {
                $posted = ([datetimeoffset]::FromUnixTimeSeconds([int64]$j.postedTs)).ToString('yyyy-MM-dd')
            }

            $title = [string](Get-JsonValue $j 'name')
            if (-not $title) { continue }
            if ($j.PSObject.Properties.Name -contains 'department' -and $j.department) {
                $title = "$title [$($j.department)]"
            }

            $rows += New-Posting -Source 'Microsoft' -Company 'Microsoft' -Title $title `
                        -Location $locText -Url ("$base" + [string](Get-JsonValue $j 'positionUrl')) -ReqId $id `
                        -Posted $posted -Content '' |
                    Add-Member -NotePropertyName DetailPath `
                        -NotePropertyValue "$base/api/pcsx/position_details?position_id=$posId&domain=microsoft.com&hl=en" -PassThru
        }
        $at += $positions.Count
        Start-Sleep -Milliseconds $script:Throttle
    } while ($positions.Count -gt 0 -and $at -lt $MaxPerQuery)
    if (-not $failed) { Write-Host " $($at - $StartAt) seen" -ForegroundColor DarkGray }
    return [pscustomobject]@{ Rows = @($rows); Collected = $at; Failed = $failed; Error = $err }
}

function Get-MicrosoftGapText {
    <# How a query that gave up is named in the log: nothing read is NOT
       COLLECTED, some rows read is partly collected. #>
    param([int]$Collected)
    if ($Collected -eq 0) { return 'NOT COLLECTED this run' }
    return "only partly collected ($Collected rows)"
}

function Get-MicrosoftJobs {
    <# apply.careers.microsoft.com/api/pcsx/search -> { data: { positions: [ ... ] } }
       A query that runs out of 429 retries is queued in $script:MicrosoftRetry and
       read again by Invoke-MicrosoftRetryPass after every other source. Before
       1.8.1 it was simply lost: at ThrottleMs 6000 the 16 Nov 2026 run still lost
       the tail of two queries. #>
    param($Src)
    $out  = @()
    $seen = @{}
    $script:RetryLater = $true   # a give-up here is queued, not lost (Get-GiveUpLevel)
    try {
        foreach ($q in $Src.Queries) {
            foreach ($loc in $Src.Locations) {
                $res = Get-MicrosoftQuery -Query $q -Location $loc -StartAt 0 -Seen $seen
                $out += $res.Rows
                if ($res.Failed) {
                    # A lost query used to be one WARN among dozens of retry lines. Name
                    # the gap so whoever reads the run can see what is missing.
                    Write-Log "  Microsoft query '$q' ($loc) stopped at $($res.Collected) rows : $($res.Error) -- queued for a retry after the other sources" 'WARN'
                    $script:MicrosoftRetry += [pscustomobject]@{
                        Src = $Src; Query = $q; Location = $loc; StartAt = $res.Collected; Seen = $seen; FailedAt = Get-Date }
                }
            }
        }
    } finally { $script:RetryLater = $false }
    return $out
}

function Get-RetryCoolOffWait {
    <# Seconds still to wait before the retry pass: the cool-off counts from the
       last failure, so time spent on other sources already counts towards it. #>
    param([int]$CoolOffSec, [datetime]$LastFailure, [datetime]$Now)
    if (-not $PSBoundParameters.ContainsKey('Now')) { $Now = Get-Date }
    $left = $CoolOffSec - ($Now - $LastFailure).TotalSeconds
    if ($left -le 0) { return 0 }
    return [int][math]::Ceiling($left)
}

function Invoke-MicrosoftRetryPass {
    <# Reads each queued Microsoft query again from the row where it stopped,
       after a cool-off (RetryCoolOffSec on the source, default 120 s). Each one
       ends as recovered, or is named NOT COLLECTED / partly collected as before. #>
    param([object[]]$Queue)
    $Queue = @($Queue)
    if ($Queue.Count -eq 0) { return @() }
    $coolOff = 0
    foreach ($item in $Queue) {
        $c = if ($item.Src.ContainsKey('RetryCoolOffSec')) { [int]$item.Src.RetryCoolOffSec } else { 120 }
        if ($c -gt $coolOff) { $coolOff = $c }
    }
    $last    = ($Queue | ForEach-Object FailedAt | Sort-Object | Select-Object -Last 1)
    $wait    = Get-RetryCoolOffWait -CoolOffSec $coolOff -LastFailure $last
    Write-Log "-> Microsoft : retrying $($Queue.Count) quer$(if ($Queue.Count -eq 1) { 'y' } else { 'ies' }) that did not finish (waiting $wait s first)" 'STEP'
    if ($wait -gt 0) { Start-Sleep -Seconds $wait }
    $out  = @()
    $lost = 0
    foreach ($item in $Queue) {
        $script:Throttle = if ($item.Src.ContainsKey('ThrottleMs')) { [int]$item.Src.ThrottleMs } else { $PolitenessMs }
        $res = Get-MicrosoftQuery -Query $item.Query -Location $item.Location -StartAt $item.StartAt -Seen $item.Seen
        $out += $res.Rows
        if ($res.Failed) {
            Write-Log "  Microsoft query '$($item.Query)' ($($item.Location)) $(Get-MicrosoftGapText $res.Collected) after the retry : $($res.Error)" 'WARN'
            $lost++
        } else {
            Write-Log "  Microsoft query '$($item.Query)' ($($item.Location)) recovered on retry: $($res.Collected) rows" 'OK'
        }
    }
    Write-Log "   $($out.Count) more postings from the retry"
    # One line that says whether Microsoft ended complete, for whoever reads the log.
    if ($lost -eq 0) {
        Write-Log "   Microsoft complete: all $($Queue.Count) queued quer$(if ($Queue.Count -eq 1) { 'y' } else { 'ies' }) recovered on retry" 'OK'
    } else {
        Write-Log "   Microsoft INCOMPLETE: $lost of $($Queue.Count) queued quer$(if ($Queue.Count -eq 1) { 'y' } else { 'ies' }) still missing after the retry" 'WARN'
    }
    return $out
}

function Add-MicrosoftDetail {
    param($Posting)
    try {
        $d = Invoke-Json $Posting.DetailPath
        $data = $null
        if ($d.PSObject.Properties.Name -contains 'data') { $data = $d.data }
        if (-not $data) { return }

        $html = ''
        if ($data.PSObject.Properties.Name -contains 'jobDescription' -and $data.jobDescription) { $html = $data.jobDescription }
        $Posting.Content = Convert-HtmlToText $html

        # Microsoft states these as structured fields -- use them rather than guessing from prose.
        $extra = @()
        foreach ($f in 'efcustomTextWorkSite','efcustomTextRoletype','efcustomTextEmploymentType','efcustomTextRequiredTravel') {
            if ($data.PSObject.Properties.Name -contains $f -and $data.$f) { $extra += "$($f -replace '^efcustomText','') : $((@($data.$f)) -join ', ')" }
        }
        if ($extra.Count -gt 0) { $Posting.Content = ($extra -join "`n") + "`n`n" + $Posting.Content }

        $Posting.Pay          = Get-PayRange $Posting.Content
        $Posting.Degree       = Get-DegreeFlag $Posting.Content
        $Posting.NeedsLicence = [bool](Test-LicenceRequired $Posting.Content)

        # Honour the no-people-management rule at the source: Microsoft tags this explicitly.
        if ($data.PSObject.Properties.Name -contains 'efcustomTextRoletype' -and $data.efcustomTextRoletype) {
            if ((@($data.efcustomTextRoletype) -join ' ') -match '(?i)people manager') {
                $Posting.Screen = 'out'; $Posting.Reason = 'Microsoft tags this role type as people manager'
            }
        }
    } catch {
        Write-Log "  detail fetch failed for Microsoft $($Posting.ReqId): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

# ---- Dayforce ---------------------------------------------------------------
# jobs.dayforcehcm.com, confirmed live 2026-11-03. The search is a POST that
# answers 403 without a CSRF token, so each source first fetches a token from
# /api/auth/csrf in a WebRequestSession and reuses that session -- the token is
# tied to the cookie the same call sets. The search carries the full HTML
# description; pay is only on the per-posting detail call, as the structured
# attributes HiringMinRate and HiringMaxRate.

function ConvertFrom-DayforcePosting {
    <# One jobPostings[] entry from the search, reduced to the fields a posting
       needs. Pure, so the suite can test it without a network. #>
    param($Job)
    $has = { param($o, $n) $null -ne $o -and $o.PSObject.Properties.Name -contains $n -and $null -ne $o.$n -and "$($o.$n)" -ne '' }

    $id = if (& $has $Job 'jobPostingId') { [string]$Job.jobPostingId } else { '' }
    $req = if (& $has $Job 'jobReqId') { [string]$Job.jobReqId } else { $id }
    $title = if (& $has $Job 'jobTitle') { [string]$Job.jobTitle } else { '' }
    # The detail address needs the board's number. The first board is 1; an employer's
    # second one answered 404 under 1 until 1.23.3.
    $boardNo = if ((& $has $Job 'jobBoardId') -and "$($Job.jobBoardId)" -match '^\d+$') { [string]$Job.jobBoardId } else { '1' }
    # PowerShell 7 turns an ISO timestamp into a DateTime while parsing the JSON and
    # 5.1 leaves it a string. Write both back as the same ISO text.
    $posted = ''
    if (& $has $Job 'postingStartTimestampUTC') {
        $v = $Job.postingStartTimestampUTC
        $posted = if ($v -is [datetime]) {
            $v.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture)
        } else { [string]$v }
    }
    $html = if (& $has $Job 'jobDescription') { [string]$Job.jobDescription } else { '' }

    # Every location, "City, ST" where both are given, else the formatted address.
    # A virtual location becomes the word Remote in front, so Test-IsRemote and the
    # remote screen see it the way they see any other provider's remote posting.
    $locs = @()
    if (& $has $Job 'postingLocations') {
        foreach ($L in @($Job.postingLocations)) {
            $one = ''
            if ((& $has $L 'cityName') -and (& $has $L 'stateCode')) { $one = "$($L.cityName), $($L.stateCode)" }
            elseif (& $has $L 'formattedAddress') { $one = [string]$L.formattedAddress }
            elseif (& $has $L 'cityName') { $one = [string]$L.cityName }
            if ($one -and ($locs -notcontains $one)) { $locs += $one }
        }
    }
    $remote = (& $has $Job 'hasVirtualLocation') -and [bool]$Job.hasVirtualLocation
    if ($remote) { $locs = @('Remote') + $locs }

    return @{
        Id = $id; ReqId = $req; Title = $title; Posted = $posted; BoardNo = $boardNo
        Location = ($locs -join ' | '); Remote = $remote; Html = $html
    }
}

function Get-DayforcePay {
    <# Pay from a detail response's jobPostingAttributes[]. Both HiringMinRate and
       HiringMaxRate must be present: a lone figure is not a range. PayType, or a
       top figure under 500, marks an hourly rate. Returns '' when there is no range. #>
    param($Attributes)
    $vals = @{}
    foreach ($a in @($Attributes)) {
        if ($null -eq $a) { continue }
        $names = $a.PSObject.Properties.Name
        $name = ''
        foreach ($k in 'name', 'attributeName', 'code') { if ($names -contains $k -and $a.$k) { $name = [string]$a.$k; break } }
        if (-not $name) { continue }
        foreach ($k in 'value', 'attributeValue', 'displayValue', 'valueText', 'numericValue') {
            if ($names -contains $k -and $null -ne $a.$k -and "$($a.$k)" -ne '') { $vals[$name] = [string]$a.$k; break }
        }
    }
    $num = { param($v) $d = 0.0
             if ([double]::TryParse(($v -replace '[$,\s]', ''), [Globalization.NumberStyles]::Float,
                                    [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { $d } else { $null } }
    if (-not ($vals.ContainsKey('HiringMinRate') -and $vals.ContainsKey('HiringMaxRate'))) { return '' }
    $lo = & $num $vals['HiringMinRate']; $hi = & $num $vals['HiringMaxRate']
    if ($null -eq $lo -or $null -eq $hi -or $lo -le 0 -or $hi -lt $lo) { return '' }
    $hourly = ($vals.ContainsKey('PayType') -and $vals['PayType'] -match '(?i)hour') -or $hi -lt 500
    if ($hourly) { return ('${0:N2} - ${1:N2} per hour' -f $lo, $hi) }
    return ('${0:N0} - ${1:N0}' -f $lo, $hi)
}

function Get-DayforceSession {
    <# A WebRequestSession plus the CSRF token for one namespace, fetched once and
       kept for the run so the detail pass reuses it. #>
    param([string]$Namespace)
    if ($script:DayforceSessions.ContainsKey($Namespace)) { return $script:DayforceSessions[$Namespace] }
    $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
    $r = Invoke-Json -Uri 'https://jobs.dayforcehcm.com/api/auth/csrf' -WebSession $session -Label "Dayforce $Namespace CSRF token"
    $token = ''
    if ($r -and $r.PSObject.Properties.Name -contains 'csrfToken') { $token = [string]$r.csrfToken }
    if (-not $token) { throw "Dayforce $Namespace : /api/auth/csrf returned no csrfToken, so the search would answer 403" }
    $s = @{ Session = $session; Headers = @{ 'X-CSRF-TOKEN' = $token } }
    $script:DayforceSessions[$Namespace] = $s
    return $s
}

function Get-DayforceJobs {
    param($Src)
    $ns    = [string]$Src.Namespace
    $board = 'CANDIDATEPORTAL'
    if ($Src.ContainsKey('Board') -and $Src.Board) { $board = [string]$Src.Board }
    $df    = Get-DayforceSession $ns
    $uri   = "https://jobs.dayforcehcm.com/api/geo/$ns/jobposting/search"
    $out   = @()
    $seenIds = @{}
    $start = 0
    $firstPage = 0
    $cap   = 2000
    $advisedTotal = 0
    $stopReason = 'ran out of pages'

    # Same paging rule as UltiPro and Workday: maxCount is ADVISORY ONLY. Stop on
    # an empty page, a page shorter than the first, a page with nothing new, or
    # the safety cap -- never on a server-reported total.
    while ($true) {
        $body = @{ clientNamespace = $ns; jobBoardCode = $board; cultureCode = 'en-US'; paginationStart = $start }
        $r = Invoke-Json -Uri $uri -Method 'Post' -Body $body -Headers $df.Headers -WebSession $df.Session `
                         -Label "$($Src.Company) Dayforce search"
        $batch = @()
        if ($r -and $r.PSObject.Properties.Name -contains 'jobPostings' -and $r.jobPostings) { $batch = @($r.jobPostings) }
        if ($r -and $r.PSObject.Properties.Name -contains 'maxCount' -and $r.maxCount) { $advisedTotal = [int]$r.maxCount }
        if ($batch.Count -eq 0) { break }
        if ($firstPage -eq 0) { $firstPage = $batch.Count }

        $newThisPage = 0
        foreach ($j in $batch) {
            $f = ConvertFrom-DayforcePosting $j
            if (-not $f.Id -or -not $f.Title -or $seenIds.ContainsKey($f.Id)) { continue }
            $seenIds[$f.Id] = $true
            $newThisPage++
            $url = "https://jobs.dayforcehcm.com/en-US/$ns/$board/jobs/$($f.Id)"
            $detail = "https://jobs.dayforcehcm.com/api/geo/$ns/jobposting/$ns/en-US/$($f.BoardNo)/$($f.Id)"
            $out += (New-Posting -Source 'Dayforce' -Company $Src.Company -Title $f.Title `
                        -Location $f.Location -Url $url -ReqId $f.ReqId -Posted $f.Posted `
                        -Content (Convert-HtmlToText $f.Html) |
                     Add-Member -NotePropertyName DetailPath -NotePropertyValue $detail -PassThru |
                     Add-Member -NotePropertyName PostingId -NotePropertyValue $f.Id -PassThru |
                     Add-Member -NotePropertyName DayforceNamespace -NotePropertyValue $ns -PassThru)
        }

        if ($newThisPage -eq 0)          { $stopReason = 'page repeated -- board ignoring paginationStart'; break }
        if ($batch.Count -lt $firstPage) { $stopReason = 'short page'; break }
        $start += $batch.Count
        if ($out.Count -ge $cap)         { $stopReason = "safety cap $cap reached"; break }
        Start-Sleep -Milliseconds $script:Throttle
    }

    Write-Log ("   Dayforce {0}: {1} collected (advised total {2}) -- {3}" -f `
               $Src.Company, $out.Count, $advisedTotal, $stopReason)
    return $out
}

function Add-DayforceDetail {
    <# The search already carried the full description, so the detail call is made
       only for pay, and only when the text did not state it. #>
    param($Posting)
    try {
        $df = Get-DayforceSession $Posting.DayforceNamespace
        $d = Invoke-Json -Uri $Posting.DetailPath -Headers $df.Headers -WebSession $df.Session `
                         -Label "$($Posting.Company) Dayforce detail"
        $attrs = @()
        if ($d -and $d.PSObject.Properties.Name -contains 'jobPostingAttributes' -and $d.jobPostingAttributes) {
            $attrs = @($d.jobPostingAttributes)
        }
        $pay = Get-DayforcePay $attrs
        if ($pay) { $Posting.Pay = $pay }
    } catch {
        Write-Log "  detail fetch failed for $($Posting.Company) / $($Posting.Title): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

# ---- Rippling ---------------------------------------------------------------
# ats.rippling.com/<Board>/jobs, added 1.7.0. Keyless JSON. The board slug is
# case-sensitive. The v2 list is paged and gives one row per posting, with each
# location and its workplaceType; the older v1 list is unpaged and repeats a
# posting once per location under the same uuid. v2 is tried first and v1 is the
# failover. Neither list carries the description, pay or a date: those come from
# the per-posting record at /v1/board/<Board>/jobs/<id>, fetched for the postings
# that survive the title and location screen.

function ConvertFrom-RipplingListItem {
    <# One list row, v2 or v1 shape, reduced to @{ Id; Title; Url; Locations; Remote }.
       Pure, so the suite can test it without a network. Returns $null for a row
       with no id or no title. #>
    param($Item)
    $id = [string](Get-JsonValue $Item 'id')
    if (-not $id) { $id = [string](Get-JsonValue $Item 'uuid') }
    $title = [string](Get-JsonValue $Item 'name')
    if (-not $id -or [string]::IsNullOrWhiteSpace($title)) { return $null }
    $locs = @()
    $remote = $false
    foreach ($L in @(Get-JsonValue $Item 'locations')) {           # v2
        if ($null -eq $L) { continue }
        $city = [string](Get-JsonValue $L 'city'); $st = [string](Get-JsonValue $L 'stateCode')
        $one = if ($city -and $st) { "$city, $st" } else { [string](Get-JsonValue $L 'name') }
        if ([string](Get-JsonValue $L 'workplaceType') -eq 'REMOTE') { $remote = $true }
        if ($one -and ($locs -notcontains $one)) { $locs += $one }
    }
    $wl = Get-JsonValue $Item 'workLocation'                         # v1
    if ($wl) {
        $one = [string](Get-JsonValue $wl 'label')
        if ($one -and ($locs -notcontains $one)) { $locs += $one }
    }
    return @{ Id = $id; Title = $title.Trim(); Url = [string](Get-JsonValue $Item 'url'); Locations = $locs; Remote = $remote }
}

function Merge-RipplingRow {
    <# Rows from either list, one entry per id, locations joined in first-seen
       order. A remote location puts the word Remote in front, as Dayforce does,
       so Test-IsRemote and the remote screen read it like any other provider's. #>
    param($Rows)
    $byId = [ordered]@{}
    foreach ($r in @($Rows)) {
        if ($null -eq $r) { continue }
        if (-not $byId.Contains($r.Id)) { $byId[$r.Id] = @{ Id = $r.Id; Title = $r.Title; Url = $r.Url; Locations = @(); Remote = $false } }
        $m = $byId[$r.Id]
        foreach ($l in $r.Locations) { if ($m.Locations -notcontains $l) { $m.Locations += $l } }
        if ($r.Remote) { $m.Remote = $true }
    }
    $out = @()
    foreach ($m in $byId.Values) {
        $locs = $m.Locations
        # Skipped when a location already says remote, e.g. "Remote (United States)".
        if ($m.Remote -and -not @($locs | Where-Object { $_ -match '^(?i)remote\b' })) { $locs = @('Remote') + $locs }
        $out += @{ Id = $m.Id; Title = $m.Title; Url = $m.Url; Location = ($locs -join ' | ') }
    }
    return @($out)
}

function Get-RipplingPay {
    <# Pay from a detail record's payRangeDetails[]. One entry gives its own range;
       several (pay by location tier) give the lowest start to the highest end in
       one currency and frequency. Returns '' when no usable range is there. #>
    param($Ranges)
    $lo = $null; $hi = $null; $cur = ''; $freq = ''
    foreach ($r in @($Ranges)) {
        if ($null -eq $r) { continue }
        $a = Get-JsonValue $r 'rangeStart'; $b = Get-JsonValue $r 'rangeEnd'
        if ($null -eq $a -or $null -eq $b) { continue }
        $a = [double]$a; $b = [double]$b
        if ($a -le 0 -or $b -lt $a) { continue }
        $c = [string](Get-JsonValue $r 'currency'); $f = [string](Get-JsonValue $r 'frequency')
        if ($null -eq $lo) { $cur = $c; $freq = $f }
        elseif ($c -ne $cur -or $f -ne $freq) { continue }   # mixed units: keep the first kind
        if ($null -eq $lo -or $a -lt $lo) { $lo = $a }
        if ($null -eq $hi -or $b -gt $hi) { $hi = $b }
    }
    if ($null -eq $lo) { return '' }
    $sym = if (-not $cur -or $cur -eq 'USD') { '$' } else { "$cur " }
    if ($freq -match '(?i)^hour') { return ('{0}{1:N2} - {0}{2:N2} per hour' -f $sym, $lo, $hi) }
    $pay = '{0}{1:N0} - {0}{2:N0}' -f $sym, $lo, $hi
    if ($freq -and $freq -notmatch '(?i)^year') { $pay += " per $($freq.ToLower())" }
    return $pay
}

function ConvertTo-IsoText {
    <# PowerShell 7 turns an ISO timestamp into a DateTime while parsing JSON and
       5.1 leaves it a string. Either way, back to the same ISO text. #>
    param($Value)
    if ($null -eq $Value) { return '' }
    if ($Value -is [datetime]) {
        return $Value.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture)
    }
    return [string]$Value
}

function Get-RipplingJobs {
    param($Src)
    $board = [string]$Src.Board
    $api   = "https://api.rippling.com/platform/api/ats"
    $rows  = @()
    $how   = ''
    try {
        $page = 0; $size = 100; $pages = 1
        while ($page -lt $pages -and $page -lt 50) {
            $r = Invoke-Json -Uri "$api/v2/board/$board/jobs?groupJobsByLocation=true&page=$page&pageSize=$size" `
                             -Label "$($Src.Company) Rippling list"
            $items = @(Get-JsonValue $r 'items')
            $tp = Get-JsonValue $r 'totalPages'
            if ($null -ne $tp) { $pages = [int]$tp }
            if ($items.Count -eq 0) { break }
            foreach ($i in $items) { $rows += ,(ConvertFrom-RipplingListItem $i) }
            $page++
            # No totalPages in the answer: keep paging while pages come back full.
            if ($null -eq $tp -and $items.Count -ge $size) { $pages = $page + 1 }
            if ($page -lt $pages) { Start-Sleep -Milliseconds $script:Throttle }
        }
        $how = "v2 list, $page page(s)"
    } catch {
        # Failover: the older unpaged list still answers on boards where v2 does not.
        Write-Log "   Rippling $($Src.Company): v2 list failed ($($_.Exception.Message)); trying the v1 list" 'WARN'
        $rows = @()
        $r = Invoke-Json -Uri "$api/v1/board/$board/jobs" -Label "$($Src.Company) Rippling v1 list"
        foreach ($i in @($r)) { $rows += ,(ConvertFrom-RipplingListItem $i) }
        $how = 'v1 list (failover)'
    }
    $raw = @($rows).Count
    $dropped = @($rows | Where-Object { $null -eq $_ }).Count
    $out = @()
    foreach ($m in @(Merge-RipplingRow $rows)) {
        $url = if ($m.Url) { $m.Url } else { "https://ats.rippling.com/$board/jobs/$($m.Id)" }
        $out += (New-Posting -Source 'Rippling' -Company $Src.Company -Title $m.Title `
                    -Location $m.Location -Url $url -ReqId $m.Id -Posted '' -Content '' |
                 Add-Member -NotePropertyName DetailPath -NotePropertyValue "$api/v1/board/$board/jobs/$($m.Id)" -PassThru)
    }
    if ($dropped -gt 0) { Write-Log "   Rippling $($Src.Company): skipped $dropped row(s) with no id or title" 'WARN' }
    Write-Log ("   Rippling {0}: {1} postings from {2} rows -- {3}" -f $Src.Company, $out.Count, $raw, $how)
    return $out
}

function Add-RipplingDetail {
    <# Description (company and role parts), posted date and pay from the posting's
       own record. Pay from the text wins; payRangeDetails fills it when the text
       gives none. #>
    param($Posting)
    try {
        $d = Invoke-Json -Uri $Posting.DetailPath -Label "$($Posting.Company) Rippling detail"
        $html = ''
        $desc = Get-JsonValue $d 'description'
        if ($desc -is [string]) { $html = $desc }
        elseif ($desc) { $html = ([string](Get-JsonValue $desc 'role')) + "`n" + ([string](Get-JsonValue $desc 'company')) }
        $Posting.Content      = Convert-HtmlToText $html
        $Posting.Pay          = Get-PayRange $Posting.Content
        if (-not $Posting.Pay) { $Posting.Pay = Get-RipplingPay (Get-JsonValue $d 'payRangeDetails') }
        $Posting.Degree       = Get-DegreeFlag $Posting.Content
        $Posting.NeedsLicence = [bool](Test-LicenceRequired $Posting.Content)
        $posted = ConvertTo-IsoText (Get-JsonValue $d 'createdOn')
        if ($posted) { $Posting.Posted = ConvertTo-PostedDate $posted }
    } catch {
        Write-Log "  detail fetch failed for $($Posting.Company) / $($Posting.Title): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

# ---- Paylocity --------------------------------------------------------------
# recruiting.paylocity.com, added 1.8.0. Paylocity's documented job feed needs a
# key each employer keeps private, so the collector reads what every board shows
# the public instead: the board page /recruiting/jobs/All/<BoardId> carries the
# whole list as JSON in `window.pageData = {...};` near the end of the page. The
# list has title, location, remote flag and posted date but only a short snippet
# of the description; the full text and the employer's Salary Description are on
# each posting's own page, /Recruiting/Jobs/Details/<JobId>, which the detail pass
# reads for the postings that survive the title and location screen.

function Get-PaylocityPageData {
    <# The window.pageData object from a board page, or $null when the page has
       none. The match ends at ";" plus a line break, because descriptions inside
       the JSON contain semicolons. Pure, so the suite can test it. #>
    param([string]$Html)
    if (-not $Html) { return $null }
    $m = [regex]::Match($Html, '(?s)window\.pageData\s*=\s*(\{.*?\});\s*\r?\n')
    if (-not $m.Success) { return $null }
    return ($m.Groups[1].Value | ConvertFrom-Json)
}

function ConvertFrom-PaylocityJob {
    <# One pageData.Jobs[] entry reduced to @{ Id; Title; Location; Posted; Internal }.
       Returns $null for a row with no id or no title. Location is "City, ST" from
       JobLocation where it has them, else the employer's site label; a remote
       posting puts Remote in front, and a label that only says remote is dropped
       as saying nothing more. #>
    param($Job)
    $id = [string](Get-JsonValue $Job 'JobId')
    $title = [string](Get-JsonValue $Job 'JobTitle')
    if (-not $id -or [string]::IsNullOrWhiteSpace($title)) { return $null }
    $locs = @()
    $jl = Get-JsonValue $Job 'JobLocation'
    $city = [string](Get-JsonValue $jl 'City'); $st = [string](Get-JsonValue $jl 'State')
    if ($city -and $st) { $locs += "$city, $st" } elseif ($city) { $locs += $city }
    $label = [string](Get-JsonValue $Job 'LocationName')
    if (-not $locs -and $label -and $label -notmatch '(?i)\bremote\b') { $locs += $label.Trim() }
    $remote = [bool](Get-JsonValue $Job 'IsRemote')
    if ($remote -or (-not $locs -and $label -match '(?i)\bremote\b')) { $locs = @('Remote') + $locs }
    return @{
        Id = $id; Title = $title.Trim(); Location = ($locs -join ' | ')
        Posted = (ConvertTo-IsoText (Get-JsonValue $Job 'PublishedDate'))
        Internal = [bool](Get-JsonValue $Job 'IsInternal')
    }
}

function ConvertFrom-PaylocityDetail {
    <# A posting page reduced to @{ Content; Salary; JobType }. The page lays its
       parts out as <div class="job-listing-header">Name</div> followed by the
       part itself. Content is Description then Requirements; Salary is the first
       block under Salary Description, without the notices some employers put
       after it. Pure, so the suite can test it. #>
    param([string]$Html)
    $parts = @{}
    $rx = '(?is)<div class="job-listing-header">\s*([^<]+?)\s*</div>(.*?)(?=<div class="job-listing-header">|<div class="preview-bottom-apply-btn"|\z)'
    foreach ($m in [regex]::Matches([string]$Html, $rx)) {
        $name = $m.Groups[1].Value.Trim()
        if (-not $parts.ContainsKey($name)) { $parts[$name] = $m.Groups[2].Value }
    }
    $first = { param($k)
        if (-not $parts.ContainsKey($k)) { return '' }
        $b = [regex]::Match($parts[$k], '(?is)<div[^>]*>(.*?)</div>')
        if ($b.Success) { return (Convert-HtmlToText $b.Groups[1].Value) }
        return (Convert-HtmlToText $parts[$k]) }
    $text = @()
    foreach ($k in 'Description', 'Requirements') {
        if ($parts.ContainsKey($k)) { $t = Convert-HtmlToText $parts[$k]; if ($t) { $text += $t } }
    }
    return @{ Content = ($text -join "`n`n"); Salary = (& $first 'Salary Description'); JobType = (& $first 'Job Type') }
}

function Get-PaylocityJobs {
    param($Src)
    $plcHost = 'https://recruiting.paylocity.com'
    if ($Src.ContainsKey('PlcHost') -and $Src.PlcHost) { $plcHost = ([string]$Src.PlcHost).TrimEnd('/') }
    $board = [string]$Src.BoardId
    $html = Invoke-Html "$plcHost/recruiting/jobs/All/$board"
    $pd = Get-PaylocityPageData $html
    # A board page without pageData means Paylocity changed the page, not that the
    # employer has no jobs. Say so rather than report a quiet week.
    if ($null -eq $pd) { throw "Paylocity board $board : no window.pageData on the page -- the page layout may have changed" }
    $out = @()
    $noTitle = 0; $internal = 0
    foreach ($j in @(Get-JsonValue $pd 'Jobs')) {
        if ($null -eq $j) { continue }
        $f = ConvertFrom-PaylocityJob $j
        if ($null -eq $f) { $noTitle++; continue }
        if ($f.Internal) { $internal++; continue }
        $url = "$plcHost/Recruiting/Jobs/Details/$($f.Id)"
        $out += (New-Posting -Source 'Paylocity' -Company $Src.Company -Title $f.Title `
                    -Location $f.Location -Url $url -ReqId $f.Id -Posted $f.Posted -Content '' |
                 Add-Member -NotePropertyName DetailPath -NotePropertyValue $url -PassThru)
    }
    if ($noTitle -gt 0) { Write-Log "   Paylocity $($Src.Company): skipped $noTitle row(s) with no id or title" 'WARN' }
    $note = if ($internal -gt 0) { "; $internal internal-only posting(s) left out" } else { '' }
    Write-Log ("   Paylocity {0}: {1} postings on board '{2}'{3}" -f $Src.Company, $out.Count, [string](Get-JsonValue $pd 'ModuleTitle'), $note)
    return $out
}

function Add-PaylocityDetail {
    <# Full description and pay from the posting's own page. The employer's Salary
       Description wins over pay found in the text, since it is the field the
       employer filled in for pay. #>
    param($Posting)
    try {
        $d = ConvertFrom-PaylocityDetail (Invoke-Html $Posting.DetailPath)
        $Posting.Content      = $d.Content
        $pay = ''
        if ($d.Salary) { $pay = Get-PayRange $d.Salary }
        if (-not $pay) { $pay = Get-PayRange $d.Content }
        $Posting.Pay          = $pay
        $Posting.Degree       = Get-DegreeFlag $Posting.Content
        $Posting.NeedsLicence = [bool](Test-LicenceRequired $Posting.Content)
        if (-not $d.Content) { Write-Log "  detail for $($Posting.Company) / $($Posting.Title) had no Description section" 'WARN' }
    } catch {
        Write-Log "  detail fetch failed for $($Posting.Company) / $($Posting.Title): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

# ---- ApplicantPro -----------------------------------------------------------
# <tenant>.applicantpro.com, added 1.9.0. ApplicantPro (now sold as isolved
# Talent Acquisition) builds its /jobs/ page in the browser, so that page's HTML
# holds no postings. It does hold the board's domain id, and the page's own
# script asks /core/jobs/<domainId>?getParams={} for the list as JSON: id, title,
# city, state, workplace type, pay range and start date for every posting. Each
# posting's page, /jobs/<id>.html, carries a schema.org JobPosting block with the
# full description, which the detail pass reads.
#
# Failover: when the list does not answer, the tenant's sitemap,
# /job_site_map.xml, names every open posting, and each posting's page gives its
# title, place, date and pay from the same JobPosting block. That is one request
# per posting, so it is slower, but the board is not lost.

function Get-ApplicantProDomainId {
    <# The board's domain id from its /jobs/ page, or '' when the page has none.
       The page also carries rootDomainId and root_domain_id (the platform's own),
       so both patterns match the exact name only. Pure. #>
    param([string]$Html)
    $m = [regex]::Match([string]$Html, '(?<![\w])domainId\s*:\s*"?(\d+)')
    if ($m.Success) { return $m.Groups[1].Value }
    $m = [regex]::Match([string]$Html, '[{,]\s*"domain_id"\s*:\s*"?(\d+)')
    if ($m.Success) { return $m.Groups[1].Value }
    return ''
}

function ConvertTo-ApplicantProPay {
    <# A pay range from a low, a high and a unit (per hour, per year, HOUR,
       YEAR), in the same form as the other providers. '' for any other unit, such
       as the "other" on a talent-network placeholder. Pure. #>
    param($Min, $Max, [string]$Unit, [string]$Currency = 'USD')
    $freq = ''
    if ($Unit -match '(?i)hour') { $freq = 'HOUR' } elseif ($Unit -match '(?i)year|annual') { $freq = 'YEAR' }
    if (-not $freq) { return '' }
    $lo = 0.0; $hi = 0.0
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $ns = [Globalization.NumberStyles]::Float
    if (-not [double]::TryParse([string]$Min, $ns, $ci, [ref]$lo)) { return '' }
    if (-not [double]::TryParse([string]$Max, $ns, $ci, [ref]$hi)) { $hi = $lo }
    return (Get-RipplingPay @([pscustomobject]@{ rangeStart = $lo; rangeEnd = $hi; currency = $Currency; frequency = $freq }))
}

function ConvertFrom-ApplicantProJob {
    <# One data.jobs[] entry reduced to @{ Id; Title; Location; Posted; Pay; Url }.
       Returns $null for a row with no id or no title. Location is "City, ST"; a
       "Fully remote" workplace type puts Remote in front. "Work from home
       flexibility" is a hybrid arrangement, so it does not. Posted is the start
       date as yyyy-MM-dd. Pure. #>
    param($Job)
    $id = [string](Get-JsonValue $Job 'id')
    $title = [string](Get-JsonValue $Job 'title')
    if (-not $id -or [string]::IsNullOrWhiteSpace($title)) { return $null }
    $city = [string](Get-JsonValue $Job 'city')
    $st = [string](Get-JsonValue $Job 'abbreviation')
    if (-not $st) { $st = [string](Get-JsonValue $Job 'stateName') }
    $locs = @()
    if ($city -and $st) { $locs += "$city, $st" } elseif ($city) { $locs += $city } elseif ($st) { $locs += $st }
    if (-not $locs) {
        $jl = [string](Get-JsonValue $Job 'jobLocation')
        if ($jl) { $locs += $jl.Trim() }
    }
    if ([string](Get-JsonValue $Job 'workplaceType') -match '(?i)fully remote|^\s*remote\b') { $locs = @('Remote') + $locs }
    $posted = ''
    $d = [datetime]::MinValue
    $ref = [string](Get-JsonValue $Job 'startDateRef')
    if ([datetime]::TryParseExact($ref, 'MMM d, yyyy', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$d)) {
        $posted = $d.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    }
    $url = [string](Get-JsonValue $Job 'jobUrl')
    return @{
        Id = $id; Title = $title.Trim(); Location = ($locs -join ' | '); Posted = $posted; Url = $url
        Pay = (ConvertTo-ApplicantProPay (Get-JsonValue $Job 'minSalary') (Get-JsonValue $Job 'maxSalary') ([string](Get-JsonValue $Job 'payTypeFrame')))
    }
}

function ConvertFrom-ApplicantProDetail {
    <# A posting page reduced to @{ Title; Content; Location; Posted; Pay } from
       its schema.org JobPosting block, or $null when the page has none. Pure. #>
    param([string]$Html)
    foreach ($m in [regex]::Matches([string]$Html, '(?is)<script[^>]+application/ld\+json[^>]*>(.*?)</script>')) {
        $j = $null
        try { $j = $m.Groups[1].Value | ConvertFrom-Json }
        catch { Write-Verbose "ApplicantPro: an ld+json block did not parse: $($_.Exception.Message)"; continue }
        foreach ($o in @($j)) {
            if ([string](Get-JsonValue $o '@type') -ne 'JobPosting') { continue }
            $addr = Get-JsonValue (Get-JsonValue $o 'jobLocation') 'address'
            $city = [string](Get-JsonValue $addr 'addressLocality'); $st = [string](Get-JsonValue $addr 'addressRegion')
            $locs = @()
            if ($city -and $st) { $locs += "$city, $st" } elseif ($city) { $locs += $city } elseif ($st) { $locs += $st }
            if ([string](Get-JsonValue $o 'jobLocationType') -match '(?i)telecommute') { $locs = @('Remote') + $locs }
            # The date the employer gave, as it gave it: a value PowerShell 7 parsed
            # into a DateTime is formatted as is, not moved to UTC first.
            $dp = Get-JsonValue $o 'datePosted'
            $posted = ''
            if ($dp -is [datetime]) { $posted = $dp.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) }
            elseif ([string]$dp -match '^(\d{4}-\d{2}-\d{2})') { $posted = $Matches[1] }
            $pay = ''
            $bs = Get-JsonValue $o 'baseSalary'
            $v = Get-JsonValue $bs 'value'
            if ($v) {
                $cur = [string](Get-JsonValue $bs 'currency'); if (-not $cur) { $cur = 'USD' }
                $lo = Get-JsonValue $v 'minValue'; $hi = Get-JsonValue $v 'maxValue'
                if ($null -eq $lo) { $lo = Get-JsonValue $v 'value' }
                $pay = ConvertTo-ApplicantProPay $lo $hi ([string](Get-JsonValue $v 'unitText')) $cur
            }
            return @{
                Title = ([string](Get-JsonValue $o 'title')).Trim()
                Content = (Convert-HtmlToText ([string](Get-JsonValue $o 'description')))
                Location = ($locs -join ' | '); Posted = $posted; Pay = $pay
            }
        }
    }
    return $null
}

function Get-ApplicantProSitemapId {
    <# The posting ids a tenant's job_site_map.xml names, in order, once each.
       The entry for the /jobs/ page itself has no id and is left out. Pure. #>
    param([string]$Xml)
    $ids = @()
    foreach ($m in [regex]::Matches([string]$Xml, '<loc>[^<]*?/jobs/(\d+)(?:\.html)?\s*</loc>')) {
        if ($ids -notcontains $m.Groups[1].Value) { $ids += $m.Groups[1].Value }
    }
    return @($ids)
}

function Get-ApplicantProJobs {
    param($Src)
    $tenant = ([string]$Src.Tenant).Trim().ToLower()
    $base = "https://$tenant.applicantpro.com"
    $rows = @()
    $how = ''
    $noTitle = 0
    try {
        $dom = ''
        if ($Src.ContainsKey('DomainId') -and $Src.DomainId) { $dom = [string]$Src.DomainId }
        else { $dom = Get-ApplicantProDomainId (Invoke-Html "$base/jobs/") }
        if (-not $dom) { throw "no domain id on $base/jobs/ -- the page layout may have changed" }
        $r = Invoke-Json -Uri "$base/core/jobs/$($dom)?getParams=%7B%7D" -Label "$($Src.Company) ApplicantPro list"
        if (-not (Get-JsonValue $r 'success')) { throw "the list answered without success: $([string](Get-JsonValue $r 'message'))" }
        $data = Get-JsonValue $r 'data'
        if ($null -eq $data -or $data.PSObject.Properties.Name -notcontains 'jobs') { throw 'the list answer has no data.jobs' }
        foreach ($j in @(Get-JsonValue $data 'jobs')) {
            if ($null -eq $j) { continue }
            $f = ConvertFrom-ApplicantProJob $j
            if ($null -eq $f) { $noTitle++; continue }
            $f['Content'] = ''
            $rows += ,$f
        }
        $count = Get-JsonValue $data 'jobCount'
        if ($null -ne $count -and [int]$count -gt ($rows.Count + $noTitle)) {
            Write-Log ("   ApplicantPro {0}: the board says {1} postings but the list gave {2}" -f $Src.Company, $count, ($rows.Count + $noTitle)) 'WARN'
        }
        $how = "JSON list, domain $dom"
    } catch {
        Write-Log "   ApplicantPro $($Src.Company): list failed ($($_.Exception.Message)); reading the sitemap and posting pages instead" 'WARN'
        $rows = @(); $noTitle = 0
        $ids = @(Get-ApplicantProSitemapId (Invoke-Html "$base/job_site_map.xml"))
        if ($ids.Count -eq 0) { Write-Log "   ApplicantPro $($Src.Company): the sitemap names no postings either" 'WARN' }
        $failed = 0
        foreach ($id in @($ids | Select-Object -First 200)) {
            try {
                $d = ConvertFrom-ApplicantProDetail (Invoke-Html "$base/jobs/$id.html")
                if ($null -eq $d -or -not $d.Title) { $noTitle++ }
                else {
                    $rows += ,@{ Id = $id; Title = $d.Title; Location = $d.Location; Posted = $d.Posted
                                 Pay = $d.Pay; Url = "$base/jobs/$id"; Content = $d.Content }
                }
            } catch {
                $failed++
                Write-Log "   ApplicantPro $($Src.Company): posting $id did not load: $($_.Exception.Message)" 'WARN'
            }
            Start-Sleep -Milliseconds $script:Throttle
        }
        $how = "sitemap and posting pages (failover), $($ids.Count) listed"
        if ($failed -gt 0) { $how += ", $failed did not load" }
    }
    $out = @()
    foreach ($f in $rows) {
        $url = if ($f.Url) { $f.Url } else { "$base/jobs/$($f.Id)" }
        $p = New-Posting -Source 'ApplicantPro' -Company $Src.Company -Title $f.Title `
                 -Location $f.Location -Url $url -ReqId $f.Id -Posted $f.Posted -Content $f.Content
        # The employer filled the pay fields in, so they win over pay found in the text.
        if ($f.Pay) { $p.Pay = $f.Pay }
        $out += ($p | Add-Member -NotePropertyName DetailPath -NotePropertyValue "$base/jobs/$($f.Id).html" -PassThru |
                      Add-Member -NotePropertyName ListPay -NotePropertyValue ([string]$f.Pay) -PassThru)
    }
    if ($noTitle -gt 0) { Write-Log "   ApplicantPro $($Src.Company): skipped $noTitle row(s) with no id or title" 'WARN' }
    Write-Log ("   ApplicantPro {0}: {1} postings -- {2}" -f $Src.Company, $out.Count, $how)
    return $out
}

function Add-ApplicantProDetail {
    <# Full description from the posting's JobPosting block. Pay: the list's pay
       fields first, then the block's baseSalary, then pay found in the text. #>
    param($Posting)
    try {
        $d = ConvertFrom-ApplicantProDetail (Invoke-Html $Posting.DetailPath)
        if ($null -eq $d) {
            Write-Log "  detail for $($Posting.Company) / $($Posting.Title) had no JobPosting block" 'WARN'
        } else {
            $Posting.Content = $d.Content
            $pay = [string]$Posting.ListPay
            if (-not $pay) { $pay = $d.Pay }
            if (-not $pay) { $pay = Get-PayRange $d.Content }
            $Posting.Pay          = $pay
            $Posting.Degree       = Get-DegreeFlag $Posting.Content
            $Posting.NeedsLicence = [bool](Test-LicenceRequired $Posting.Content)
            if (-not $Posting.Posted -and $d.Posted) { $Posting.Posted = ConvertTo-PostedDate $d.Posted }
        }
    } catch {
        Write-Log "  detail fetch failed for $($Posting.Company) / $($Posting.Title): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

# ---- SmartRecruiters ---------------------------------------------------------
# careers.smartrecruiters.com/<Board>, added 1.14.0. SmartRecruiters' public
# Posting API (api.smartrecruiters.com) is closed to crawlers: its robots.txt
# has "Disallow: /" for every agent but LinkedInBot, so this provider never
# calls it. The career site has no robots.txt rules, and it builds its board
# on the server: the page lists every posting as a link to
# jobs.smartrecruiters.com/<Board>/<postingId>-<slug>, grouped by department.
# The board's own script loads the rest the same way, as HTML fragments:
#   more groups:      <data-more>?page=N, for N from data-page + 1 while N < data-groups-pages
#   more in a group:  <the group's data-more>?type=<data-type>&value=<data-value>&page=N
# Each group says how many postings it holds (data-qty), so the reader knows
# when it has them all. The list gives only titles; each survivor's own page
# gives the place, date and description as schema.org microdata.

function Get-SmartRecruitersBoard {
    <# The board name from a source, as given (SmartRecruiters names are case-
       sensitive, Example1 for instance). Throws on anything that is not a
       plain name, so a bad entry fails loudly. #>
    param($Src)
    $b = ''
    if ($Src.ContainsKey('Board') -and $Src.Board) { $b = ([string]$Src.Board).Trim() }
    if ($b -notmatch '^[A-Za-z0-9_-]{2,80}$') { throw "SmartRecruiters Board '$b' is not a board name (letters, digits, - and _)" }
    return $b
}

function ConvertFrom-SmartRecruitersBoard {
    <# A board page, or one of its fragments, reduced to its postings and the
       paging data the board's script reads. Returns @{ Jobs; Groups; More;
       Pages; Page }: Jobs is @{ Id; Title; Url } once per posting id, Groups is
       @{ Name; Qty; Ids; More; Type; Value } per section (a department or a
       place), and More, Pages and Page come from the js-openings-load block
       (empty or 0 when the HTML has none). A board with no groups is one flat
       list: it has More but no page count, so Pages is 0. Pure. #>
    param([string]$Html, [string]$Board)
    $Html = [string]$Html
    $jobs = [System.Collections.Generic.List[object]]::new()
    $seen = @{}
    $linkRx = '(?is)<a[^>]+href="(https?://jobs\.smartrecruiters\.com/' + [regex]::Escape($Board) + '/(\d{6,})(?:-[^"]*)?)"[^>]*>(.*?)</a>'
    foreach ($m in [regex]::Matches($Html, $linkRx)) {
        $id = $m.Groups[2].Value
        if ($seen.ContainsKey($id)) { continue }
        $inner = $m.Groups[3].Value
        $t = [regex]::Match($inner, '(?is)<h4[^>]*>(.*?)</h4>')
        $title = if ($t.Success) { Convert-HtmlToText $t.Groups[1].Value } else { Convert-HtmlToText $inner }
        if ([string]::IsNullOrWhiteSpace($title)) { continue }
        $seen[$id] = $true
        $jobs.Add(@{ Id = $id; Title = $title.Trim(); Url = [Net.WebUtility]::HtmlDecode($m.Groups[1].Value) })
    }
    $groups = @()
    foreach ($s in [regex]::Matches($Html, '(?is)<section\b[^>]*\bdata-qty="(\d+)"[^>]*>.*?</section>')) {
        $sec = $s.Value
        $name = ''
        $n = [regex]::Match($sec, '(?is)class="[^"]*opening-title[^"]*"[^>]*>(.*?)</h3>')
        if ($n.Success) { $name = Convert-HtmlToText $n.Groups[1].Value }
        $more = ''; $type = ''; $value = ''
        $b = [regex]::Match($sec, '(?is)<[a-z]+\b[^>]*\bdata-more="([^"]+)"[^>]*>')
        if ($b.Success) {
            $more = [Net.WebUtility]::HtmlDecode($b.Groups[1].Value)
            $tag = $b.Value
            if ($tag -match '\bdata-type="([^"]*)"') { $type = $Matches[1] }
            # The value arrives encoded ("Harborview%2C%20WM") and is encoded again when
            # the address is built, so it is kept here in plain text.
            if ($tag -match '\bdata-value="([^"]*)"') { $value = [uri]::UnescapeDataString([Net.WebUtility]::HtmlDecode($Matches[1])) }
        }
        $ids = @([regex]::Matches($sec, '(?i)jobs\.smartrecruiters\.com/' + [regex]::Escape($Board) + '/(\d{6,})') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
        $groups += ,@{ Name = $name; Qty = [int]$s.Groups[1].Value; Ids = $ids; More = $more; Type = $type; Value = $value }
    }
    $more = ''; $pages = 0; $page = 0
    # A div on a grouped board, the ul of postings itself on a flat one.
    $l = [regex]::Match($Html, '(?is)<(?:div|ul)\b[^>]*class="[^"]*js-openings-load[^"]*"[^>]*>|<div\b[^>]*data-groups-pages="[^"]*"[^>]*>')
    if ($l.Success) {
        if ($l.Value -match '\bdata-more="([^"]+)"') { $more = [Net.WebUtility]::HtmlDecode($Matches[1]) }
        if ($l.Value -match '\bdata-groups-pages="(\d+)"') { $pages = [int]$Matches[1] }
        if ($l.Value -match '\bdata-page="(\d+)"') { $page = [int]$Matches[1] }
    }
    return @{ Jobs = @($jobs); Groups = @($groups); More = $more; Pages = $pages; Page = $page }
}

function Get-SmartRecruitersUrl {
    <# A board-relative path (/Board/api/groups) as a full careers-host URL with
       its query appended. Only careers.smartrecruiters.com paths are followed. Pure. #>
    param([string]$Path, [string]$Query)
    if ($Path -match '^(?i)https?://') {
        if (([uri]$Path).Host -ne 'careers.smartrecruiters.com') { throw "not a careers.smartrecruiters.com path: $Path" }
        $u = $Path
    } else { $u = 'https://careers.smartrecruiters.com/' + $Path.TrimStart('/') }
    $sep = if ($u.Contains('?')) { '&' } else { '?' }
    return $u + $sep + $Query
}

function ConvertFrom-SmartRecruitersJobPage {
    <# A posting page reduced to @{ Title; Location; Posted; Content } from its
       schema.org microdata, or $null when it has no title. Location is
       "City, Region" in the United States (or with no country), "City, Country"
       elsewhere, with Remote in front for a remote workplace type. Content is
       the job-section text: company, job description, qualifications and
       additional information. Pure. #>
    param([string]$Html)
    $Html = [string]$Html
    $t = [regex]::Match($Html, '(?is)<h1[^>]*itemprop="title"[^>]*>(.*?)</h1>')
    if (-not $t.Success) { return $null }
    $title = Convert-HtmlToText $t.Groups[1].Value
    if ([string]::IsNullOrWhiteSpace($title)) { return $null }
    $meta = {
        param($k)
        $m = [regex]::Match($Html, '(?is)<meta[^>]*itemprop="' + $k + '"[^>]*content="([^"]*)"')
        if ($m.Success) { ([Net.WebUtility]::HtmlDecode($m.Groups[1].Value)).Trim() } else { '' }
    }
    $city = & $meta 'addressLocality'; $region = & $meta 'addressRegion'; $country = & $meta 'addressCountry'
    $place = @()
    if ($city) { $place += $city }
    if (-not $country -or $country -match '^(?i)(US|USA|United States( of America)?)$') { if ($region) { $place += $region } }
    else { $place += $country }
    $loc = ($place -join ', ')
    $wt = [regex]::Match($Html, '(?i)workplaceType="([^"]*)"')
    if ($wt.Success -and $wt.Groups[1].Value -match '(?i)^remote') { $loc = (@('Remote', $loc) | Where-Object { $_ }) -join ' | ' }
    $posted = ''
    $dp = & $meta 'datePosted'
    if ($dp -match '^(\d{4}-\d{2}-\d{2})') { $posted = $Matches[1] }
    $parts = @([regex]::Matches($Html, '(?is)<section\b[^>]*class="[^"]*job-section[^"]*"[^>]*>(.*?)</section>') | ForEach-Object { Convert-HtmlToText $_.Groups[1].Value } | Where-Object { $_ })
    return @{ Title = $title.Trim(); Location = $loc; Posted = $posted; Content = ($parts -join "`n`n") }
}

function Get-SmartRecruitersJobs {
    param($Src)
    $board = Get-SmartRecruitersBoard $Src
    $all = [ordered]@{}
    $groups = @()
    $add = { param($r) foreach ($j in @($r.Jobs)) { if (-not $all.Contains($j.Id)) { $all[$j.Id] = $j } } }

    $first = ConvertFrom-SmartRecruitersBoard (Invoke-Html "https://careers.smartrecruiters.com/$board") $board
    & $add $first
    $groups += @($first.Groups)
    # A flat list names no number of pages, so it is read until a page adds nothing.
    if ($first.More -and $first.Pages -eq 0) {
        $done = $false
        for ($p = $first.Page + 1; $p -le 200; $p++) {
            Start-Sleep -Milliseconds $script:Throttle
            $before = $all.Count
            try { & $add (ConvertFrom-SmartRecruitersBoard (Invoke-Html (Get-SmartRecruitersUrl $first.More "page=$p")) $board) }
            catch {
                Write-Log ("   SmartRecruiters {0}: page {1} failed ({2}); keeping the {3} postings read so far" -f $Src.Company, $p, $_.Exception.Message, $all.Count) 'WARN'
                $done = $true; break
            }
            if ($all.Count -eq $before) { $done = $true; break }
        }
        if (-not $done) { Write-Log ("   SmartRecruiters {0}: stopped after 200 pages with {1} postings; the board may have more" -f $Src.Company, $all.Count) 'WARN' }
    }
    # More groups: the script asks for page data-page + 1 while it is below data-groups-pages.
    elseif ($first.More) {
        for ($p = $first.Page + 1; $p -lt $first.Pages -and $p -le 50; $p++) {
            Start-Sleep -Milliseconds $script:Throttle
            $r = ConvertFrom-SmartRecruitersBoard (Invoke-Html (Get-SmartRecruitersUrl $first.More "page=$p")) $board
            if ($r.Jobs.Count -eq 0 -and $r.Groups.Count -eq 0) { break }
            & $add $r
            $groups += @($r.Groups)
        }
    }
    # More in a group: a group that shows fewer postings than its data-qty has a "more" link.
    $qty = 0
    foreach ($g in $groups) {
        $qty += $g.Qty
        $have = @($g.Ids).Count
        if ($have -ge $g.Qty -or -not $g.More -or -not $g.Value) { continue }
        $type = if ($g.Type) { $g.Type } else { 'department' }
        for ($p = 1; $have -lt $g.Qty -and $p -le 50; $p++) {
            Start-Sleep -Milliseconds $script:Throttle
            $q = 'type=' + [uri]::EscapeDataString($type) + '&value=' + [uri]::EscapeDataString($g.Value) + "&page=$p"
            $r = ConvertFrom-SmartRecruitersBoard (Invoke-Html (Get-SmartRecruitersUrl $g.More $q)) $board
            $before = $all.Count
            & $add $r
            $gained = $all.Count - $before
            if ($gained -le 0) { break }
            $have += $gained
        }
    }
    if ($qty -gt $all.Count) {
        Write-Log ("   SmartRecruiters {0}: the board's groups say {1} postings but {2} were read" -f $Src.Company, $qty, $all.Count) 'WARN'
    }
    $out = @()
    foreach ($j in $all.Values) {
        $url = "https://jobs.smartrecruiters.com/$board/$($j.Id)"
        $p = New-Posting -Source 'SmartRecruiters' -Company $Src.Company -Title $j.Title `
                 -Location '' -Url $j.Url -ReqId $j.Id -Posted '' -Content ''
        $out += ($p | Add-Member -NotePropertyName DetailPath -NotePropertyValue $url -PassThru)
    }
    Write-Log ("   SmartRecruiters {0}: {1} postings in {2} groups (board {3})" -f $Src.Company, $out.Count, @($groups).Count, $board)
    return $out
}

function Add-SmartRecruitersDetail {
    <# Place, date and description from the posting's own page. The list has
       none of them, so the location screen runs again after this. #>
    param($Posting)
    try {
        $d = ConvertFrom-SmartRecruitersJobPage (Invoke-Html $Posting.DetailPath)
        if ($null -eq $d) {
            Write-Log "  detail for $($Posting.Company) / $($Posting.Title) had no title in its page" 'WARN'
        } else {
            $Posting.Content = $d.Content
            if ($d.Location) { $Posting.Location = $d.Location }
            if ($d.Posted -and -not $Posting.Posted) { $Posting.Posted = ConvertTo-PostedDate $d.Posted }
            $Posting.Pay          = Get-PayRange $d.Content
            $Posting.Degree       = Get-DegreeFlag $Posting.Content
            $Posting.NeedsLicence = [bool](Test-LicenceRequired $Posting.Content)
        }
    } catch {
        Write-Log "  detail fetch failed for $($Posting.Company) / $($Posting.Title): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

# ---- Jobvite ----------------------------------------------------------------
# jobs.jobvite.com/<Board>, added 1.19.0. The host serves no robots.txt rules, and
# it builds its pages on the server. /<Board>/jobs shows each category's first few
# postings only, so the reader uses /<Board>/search, which lists every posting 50
# to a page with the count ("1-50 of 76") and a Next link. A row gives the title
# and place. Each survivor's own page has a schema.org JobPosting block with the
# date, every place, the pay fields and the full text.
#
# Employers style the board themselves: some lay the rows out as a table and some
# as blocks, so the reader goes by the jv-job-list-* class names both share.
#
# Failover: when the search page does not answer or lists nothing, the reader
# takes what /<Board>/jobs shows and warns that the list may be short.

function Get-JobviteBoard {
    <# The board name from a source, as given. Throws on anything that is not a
       plain name, so a bad entry fails loudly. #>
    param($Src)
    $b = ''
    if ($Src.ContainsKey('Board') -and $Src.Board) { $b = ([string]$Src.Board).Trim() }
    if ($b -notmatch '^[A-Za-z0-9_-]{2,80}$') { throw "Jobvite Board '$b' is not a board name (letters, digits, - and _)" }
    return $b
}

function ConvertTo-JobvitePlace {
    <# The text of a row's location cell as a Location. "Remote, United States"
       gives "Remote | United States" and "Remote, 4 Locations" gives
       "Remote | 4 Locations"; the posting's page names the places. "Hybrid
       Remote" is dropped, since a hybrid posting is tied to its place. A site
       name after the dash is dropped too. Pure. #>
    param([string]$Html)
    $t = ((Convert-HtmlToText $Html) -replace '\s+', ' ').Trim()
    $t = ($t -replace '\s*\u2014.*$', '').Trim(' ', ',')
    $remote = $false
    if ($t -match '^(?i)hybrid(\s+remote)?\b[\s,]*(.*)$') { $t = $Matches[2] }
    elseif ($t -match '^(?i)remote\b[\s,]*(.*)$') { $remote = $true; $t = $Matches[1] }
    $t = ($t -replace '\s+,', ',').Trim(' ', ',')
    # A site name can follow the count ("2 Locations Operations Center"); the
    # location screen knows only the bare count as a multi-place posting.
    if ($t -match '^(?i)(\d+ Locations?)\b') { $t = $Matches[1] }
    if ($remote) { return ((@('Remote', $t) | Where-Object { $_ }) -join ' | ') }
    return $t
}

function ConvertFrom-JobviteList {
    <# A search or jobs page reduced to @{ Jobs; Total; Next }: Jobs is
       @{ Id; Title; Location } once per posting id, Total is the count the page
       states (0 when it states none) and Next is the path of the next page ('' on
       the last). Ids are case-sensitive. Only links to this board count. A row
       is a link inside the title cell, or on some boards one link around the
       title and place cells. Pure. #>
    param([string]$Html, [string]$Board)
    $Html = [string]$Html
    $b = [regex]::Escape($Board)
    $jobs = [System.Collections.Generic.List[object]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $rowRx = '(?is)class="[^"]*\bjv-job-list-name\b[^"]*"[^>]*>\s*<a\b[^>]*\bhref="[^"]*/' + $b + '/job/(\w+)[^"]*"[^>]*>(.*?)</a>' +
             '(?:\s|</?(?:td|div|span)>)*(?:<(?:td|div|span)\b[^>]*class="[^"]*\bjv-job-list-location\b[^"]*"[^>]*>((?:[^<]|<(?!/?(?:div|td|tr)\b)[^>]*>|<div\b[^>]*>[^<]*</div>)*))?'
    foreach ($m in [regex]::Matches($Html, $rowRx)) {
        $title = Convert-HtmlToText $m.Groups[2].Value
        if ([string]::IsNullOrWhiteSpace($title) -or -not $seen.Add($m.Groups[1].Value)) { continue }
        $jobs.Add(@{ Id = $m.Groups[1].Value; Title = $title; Location = (ConvertTo-JobvitePlace $m.Groups[3].Value) })
    }
    # The whole row is the link (1.23.6).
    foreach ($m in [regex]::Matches($Html, '(?is)<a\b[^>]*\bhref="[^"]*/' + $b + '/job/(\w+)[^"]*"[^>]*>(.*?)</a>')) {
        $cell = { param($n) $c = [regex]::Match($m.Groups[2].Value, '(?is)<(div|span)\b[^>]*class="[^"]*\bjv-job-list-' + $n + '\b[^"]*"[^>]*>((?:[^<]|<(?!/?div\b)[^>]*>|<div\b[^>]*>[^<]*</div>)*)'); $c.Groups[2].Value }
        $title = Convert-HtmlToText (& $cell 'name')
        if ([string]::IsNullOrWhiteSpace($title) -or -not $seen.Add($m.Groups[1].Value)) { continue }
        $jobs.Add(@{ Id = $m.Groups[1].Value; Title = $title.Trim(); Location = (ConvertTo-JobvitePlace (& $cell 'location')) })
    }
    $total = 0
    $c = [regex]::Match($Html, '(?is)class="[^"]*\bjv-pagination-text\b[^"]*"[^>]*>\s*[\d,]+\s*-\s*[\d,]+\s+of\s+([\d,]+)')
    if ($c.Success) { $total = [int]($c.Groups[1].Value -replace ',', '') }
    $next = ''
    foreach ($a in [regex]::Matches($Html, '(?is)<a\b[^>]*>')) {
        if ($a.Value -notmatch '\bjv-pagination-next\b' -or $a.Value -notmatch '(?i)\bhref="([^"]+)"') { continue }
        $h = [Net.WebUtility]::HtmlDecode($Matches[1])
        if ($h -match "^(?i)/$b/search/?\?") { $next = $h }
    }
    return @{ Jobs = @($jobs); Total = $total; Next = $next }
}

function ConvertTo-JobvitePay {
    <# A pay range from the posting's baseSalary, or '' when the fields are blank.
       Some employers enter an hourly rate and leave the unit at "Annually"
       ("23.15 - 34.65 Annually"), so a yearly top under 300 is read as hourly. Pure. #>
    param($Min, $Max, [string]$Unit, [string]$Currency)
    $top = 0.0
    $t = if ([string]$Max) { [string]$Max } else { [string]$Min }
    if (-not [double]::TryParse($t, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$top)) { return '' }
    if ($Unit -match '(?i)year|annual' -and $top -lt 300) { $Unit = 'HOUR' }
    if (-not $Currency) { $Currency = 'USD' }
    return (ConvertTo-ApplicantProPay $Min $Max $Unit $Currency)
}

function ConvertFrom-JobvitePage {
    <# A posting page reduced to @{ Title; Content; Location; Posted; Pay } from
       its JobPosting block. When the block is missing or does not parse, the
       title, text and place come from the page's own markup, which has no date.
       $null when neither is there. Location is each place as "City, State",
       joined with " | ", with Remote in front for a remote posting; the page line
       that says "Hybrid Remote" outranks the block's telecommute flag. Pure. #>
    param([string]$Html)
    $Html = [string]$Html
    $meta = ''
    $mm = [regex]::Match($Html, '(?is)<p\b[^>]*class="[^"]*\bjv-job-detail-meta\b[^"]*"[^>]*>(.*?)</p>')
    if ($mm.Success) { $meta = ((Convert-HtmlToText $mm.Groups[1].Value) -replace '\s+', ' ').Trim() }
    $hybrid = $meta -match '(?i)\bhybrid\b'
    foreach ($m in [regex]::Matches($Html, '(?is)<script[^>]+application/ld\+json[^>]*>(.*?)</script>')) {
        $j = $null
        try { $j = $m.Groups[1].Value | ConvertFrom-Json }
        catch { Write-Verbose "Jobvite: an ld+json block did not parse: $($_.Exception.Message)"; continue }
        foreach ($o in @($j)) {
            if ([string](Get-JsonValue $o '@type') -ne 'JobPosting') { continue }
            $locs = @()
            foreach ($pl in @(Get-JsonValue $o 'jobLocation')) {
                $addr = Get-JsonValue $pl 'address'
                $city = [string](Get-JsonValue $addr 'addressLocality'); $st = [string](Get-JsonValue $addr 'addressRegion')
                $country = [string](Get-JsonValue $addr 'addressCountry')
                $w = @($city, $st)
                if (-not $city -or $country -notmatch '^(?i)(|US|USA|United States( of America)?)$') { $w += $country }
                $one = (@($w | Where-Object { $_ }) -join ', ')
                if ($one -and $locs -notcontains $one) { $locs += $one }
            }
            if (-not $hybrid -and [string](Get-JsonValue $o 'jobLocationType') -match '(?i)telecommute') { $locs = @('Remote') + $locs }
            $dp = Get-JsonValue $o 'datePosted'
            $posted = ''
            if ($dp -is [datetime]) { $posted = $dp.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) }
            elseif ([string]$dp -match '^(\d{4}-\d{2}-\d{2})') { $posted = $Matches[1] }
            $bs = Get-JsonValue $o 'baseSalary'; $v = Get-JsonValue $bs 'value'
            return @{
                Title = ([string](Get-JsonValue $o 'title')).Trim()
                Content = (Convert-HtmlToText ([string](Get-JsonValue $o 'description')))
                Location = ($locs -join ' | '); Posted = $posted
                Pay = (ConvertTo-JobvitePay (Get-JsonValue $v 'minValue') (Get-JsonValue $v 'maxValue') ([string](Get-JsonValue $v 'unitText')) ([string](Get-JsonValue $bs 'currency')))
            }
        }
    }
    $t = [regex]::Match($Html, '(?is)<h2\b[^>]*class="[^"]*\bjv-header\b[^"]*"[^>]*>(.*?)</h2>')
    $d = [regex]::Match($Html, '(?is)<div\b[^>]*class="[^"]*\bjv-job-detail-description\b[^"]*"[^>]*>(.*?)(?:<div\b[^>]*class="[^"]*\bjv-job-detail-bottom-actions\b|<footer\b|</body>|$)')
    if (-not $t.Success -or -not $d.Success) { return $null }
    # Place unknown here: the line mixes the category in with the places.
    $loc = if (-not $hybrid -and $meta -match '(?i)\bremote\b') { 'Remote' } else { '' }
    return @{ Title = (Convert-HtmlToText $t.Groups[1].Value); Content = (Convert-HtmlToText $d.Groups[1].Value); Location = $loc; Posted = ''; Pay = '' }
}

function Get-JobviteJobs {
    param($Src)
    $board = Get-JobviteBoard $Src
    $base = 'https://jobs.jobvite.com'
    $rows = [System.Collections.Generic.List[object]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $total = 0; $pages = 0; $empty = $false; $how = 'search pages'
    try {
        $path = "/$board/search?p=0"
        while ($path -and $pages -lt 60) {
            if ($pages -gt 0) { Start-Sleep -Milliseconds $script:Throttle }
            $r = ConvertFrom-JobviteList (Invoke-Html "$base$path") $board
            $pages++
            if ($r.Total -gt $total) { $total = $r.Total }
            $gained = 0
            foreach ($j in $r.Jobs) { if ($seen.Add($j.Id)) { $rows.Add($j); $gained++ } }
            # A page that adds nothing would only repeat itself.
            $path = if ($gained -gt 0) { $r.Next } else { '' }
        }
        if ($rows.Count -eq 0 -and $total -gt 0) { throw "the search page says $total postings but none could be read" }
        if ($rows.Count -eq 0) { $empty = $true; throw 'the search page lists no postings' }
    } catch {
        $why = $_.Exception.Message
        if ($rows.Count -eq 0) {
            $r = ConvertFrom-JobviteList (Invoke-Html "$base/$board/jobs") $board
            foreach ($j in $r.Jobs) { if ($seen.Add($j.Id)) { $rows.Add($j) } }
            $how = 'jobs page (failover)'
            if ($rows.Count -gt 0) { Write-Log "   Jobvite $($Src.Company): search failed ($why); read the jobs page instead, which may leave postings out" 'WARN' }
            elseif ($empty) { Write-Log "   Jobvite $($Src.Company): the search page and the jobs page list no postings; check the board name if the employer is hiring" 'WARN' }
            else { throw "search failed ($why) and the jobs page lists no postings" }
        } else { Write-Log "   Jobvite $($Src.Company): search page $($pages + 1) failed ($why); keeping the $($rows.Count) postings read so far" 'WARN' }
    }
    if ($how -eq 'search pages' -and $total -gt $rows.Count) {
        Write-Log "   Jobvite $($Src.Company): the board says $total postings but $($rows.Count) were read" 'WARN'
    }
    $out = @()
    foreach ($j in $rows) {
        $url = "$base/$board/job/$($j.Id)"
        $p = New-Posting -Source 'Jobvite' -Company $Src.Company -Title $j.Title `
                 -Location $j.Location -Url $url -ReqId $j.Id -Posted '' -Content ''
        $out += ($p | Add-Member -NotePropertyName DetailPath -NotePropertyValue $url -PassThru)
    }
    Write-Log ("   Jobvite {0}: {1} postings -- {2} (board {3})" -f $Src.Company, $out.Count, $how, $board)
    return $out
}

function Add-JobviteDetail {
    <# Text, places, date and pay from the posting's own page. The places replace
       a list row's "4 Locations", so the location screen runs again after this.
       The employer's pay fields win over pay found in the text. #>
    param($Posting)
    try {
        $d = ConvertFrom-JobvitePage (Invoke-Html $Posting.DetailPath)
        if ($null -eq $d) {
            Write-Log "  detail for $($Posting.Company) / $($Posting.Title) had no posting text in its page" 'WARN'
        } else {
            $Posting.Content = $d.Content
            if ($d.Location -and ($d.Location -ne 'Remote' -or -not $Posting.Location)) { $Posting.Location = $d.Location }
            if ($d.Posted -and -not $Posting.Posted) { $Posting.Posted = ConvertTo-PostedDate $d.Posted }
            $Posting.Pay          = if ($d.Pay) { $d.Pay } else { Get-PayRange $d.Content }
            $Posting.Degree       = Get-DegreeFlag $Posting.Content
            $Posting.NeedsLicence = [bool](Test-LicenceRequired $Posting.Content)
        }
    } catch {
        Write-Log "  detail fetch failed for $($Posting.Company) / $($Posting.Title): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

# ---- SuccessFactors ---------------------------------------------------------
# An SAP SuccessFactors career site on the employer's own address, such as
# https://jobs.example.com, added 1.20.0. BaseUrl names it, because the address
# belongs to the employer. The site builds /search/ on the server: 25 rows to a
# page from ?startrow=N, with the title, first place and date, and a label that
# gives the total. Each survivor's own page has every place and the full text as
# schema.org microdata.
#
# These sites share one robots.txt, which closes the apply, sign-up and
# /services/ paths; /search/, /job/ and /sitemap.xml are open.
#
# Other layouts show postings as tiles, or build them in the browser through
# /services/, so their search page has no rows to read. /sitemap.xml covers both:
# on most sites it is a feed of every open posting with its title, one place and
# full text, in one request. It leaves out the posted date and any further places,
# so each survivor's own page is still read.
#
# Failover: the same feed stands in for a search page that does not answer. Where
# /sitemap.xml only lists addresses, each posting's page is read instead. That is
# one request per posting, so it is slower, but the board is not lost.

function Get-SuccessFactorsBase {
    <# The career site's origin from a source's BaseUrl. A longer address, such as
       a pasted search page, is cut back to its host. Throws on anything that is
       not an https address, so a bad entry fails loudly. #>
    param($Src)
    $b = ''
    if ($Src.ContainsKey('BaseUrl') -and $Src.BaseUrl) { $b = ([string]$Src.BaseUrl).Trim() }
    $m = [regex]::Match($b, '^(?i)https://([a-z0-9-]+(?:\.[a-z0-9-]+)+)(?:[/?#]|$)')
    if (-not $m.Success) { throw "SuccessFactors BaseUrl '$b' is not an https:// career site address" }
    return 'https://' + $m.Groups[1].Value.ToLower()
}

function ConvertTo-SuccessFactorsPlace {
    <# "Harborview, WM, US, 98005" as "Harborview, WM": the postal code goes, and
       so does the country when it is the United States. "+1 more..." becomes a
       second entry, because the location screen treats several places as unknown
       until the posting's page names them. A country code after a region is
       spelled out, so "Eastport, WM, CA" is not read as California. Pure. #>
    param([string]$Text)
    $t = ($Text -replace '\s+', ' ').Trim()
    $more = ''
    if ($t -match '^(.*?)\s*\+\s*(\d+)\s+more\b') { $t = $Matches[1]; $more = "$($Matches[2]) more" }
    $w = @($t -split '\s*,\s*' | Where-Object { $_ })
    if ($w.Count -gt 1 -and $w[-1] -match '\d') { $w = @($w[0..($w.Count - 2)]) }
    if ($w.Count -gt 1 -and $w[-1] -match '^(?i)(US|USA|United States)$') { $w = @($w[0..($w.Count - 2)]) }
    elseif ($w.Count -gt 2 -and $w[-1] -cmatch '^[A-Z]{2}$') {
        try { $w[-1] = [Globalization.RegionInfo]::new($w[-1]).EnglishName }
        catch { Write-Verbose "'$($w[-1])' is not a country code, kept as it is" }
    }
    return ((@(($w -join ', '), $more) | Where-Object { $_ }) -join ' | ')
}

function ConvertTo-SuccessFactorsDate {
    <# "Dec 3, 2026", or the microdata's "Thu Dec 03 08:00:00 UTC 2026", as
       yyyy-MM-dd; '' for any other form, so another language's day and month
       order is never guessed at. Pure. #>
    param([string]$Text)
    $t = ($Text -replace '\s+', ' ').Trim()
    if ($t -match '^[A-Za-z]{3} ([A-Za-z]{3} \d{1,2}) \d{2}:\d{2}:\d{2} \S+ (\d{4})$') { $t = "$($Matches[1]), $($Matches[2])" }
    $d = [datetime]::MinValue
    if ([datetime]::TryParseExact($t, [string[]]@('MMM d, yyyy', 'MMM dd, yyyy'), [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$d)) {
        return $d.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    }
    return ''
}

function ConvertFrom-SuccessFactorsList {
    <# A search page reduced to @{ Jobs; Total }: Jobs is @{ Id; Title; Location;
       Posted; Path } once per posting id, Total is the count in the page label (0
       when there is none). A row repeats its title and place for phones, so the
       first of each is taken. Pure. #>
    param([string]$Html)
    $Html = [string]$Html
    $jobs = [System.Collections.Generic.List[object]]::new()
    $seen = @{}
    foreach ($m in [regex]::Matches($Html, '(?is)<tr\b[^>]*class="[^"]*\bdata-row\b[^"]*"[^>]*>(.*?)</tr>')) {
        $row = $m.Groups[1].Value
        $a = [regex]::Match($row, '(?is)<a\b[^>]*\bhref="(/(?:[\w-]+/)?job/[^"]*?/(\d+)/?)"[^>]*>(.*?)</a>')
        if (-not $a.Success -or $seen.ContainsKey($a.Groups[2].Value)) { continue }
        $title = Convert-HtmlToText $a.Groups[3].Value
        if ([string]::IsNullOrWhiteSpace($title)) { continue }
        $seen[$a.Groups[2].Value] = $true
        $loc = ''; $posted = ''
        $l = [regex]::Match($row, '(?is)<span\b[^>]*class="jobLocation"[^>]*>(.*?)</span>')
        if ($l.Success) { $loc = ConvertTo-SuccessFactorsPlace (Convert-HtmlToText $l.Groups[1].Value) }
        $d = [regex]::Match($row, '(?is)<span\b[^>]*class="jobDate\b[^"]*"[^>]*>(.*?)</span>')
        if ($d.Success) { $posted = ConvertTo-SuccessFactorsDate (Convert-HtmlToText $d.Groups[1].Value) }
        $jobs.Add(@{ Id = $a.Groups[2].Value; Title = $title; Location = $loc; Posted = $posted; Path = [Net.WebUtility]::HtmlDecode($a.Groups[1].Value) })
    }
    $total = 0
    $p = [regex]::Match($Html, '(?is)class="[^"]*\bpaginationLabel\b[^"]*"[^>]*>(.*?)</span>')
    if ($p.Success) {
        $n = @([regex]::Matches((Convert-HtmlToText $p.Groups[1].Value), '\d[\d,.]*') | ForEach-Object { $_.Value -replace '[,.]', '' })
        if ($n.Count -ge 3) { $total = [int]$n[-1] }
    }
    return @{ Jobs = @($jobs); Total = $total }
}

function ConvertFrom-SuccessFactorsPage {
    <# A posting page reduced to @{ Title; Content; Location; Posted } from its
       microdata, or $null when it has no title or no text. Location is every
       place joined with " | ". Employers name their own work-arrangement field, so
       Remote goes in front only when a field whose label mentions remote or
       hybrid work has a value that starts with Remote. Pure. #>
    param([string]$Html)
    $Html = [string]$Html
    $t = [regex]::Match($Html, '(?is)<span\b[^>]*\bitemprop="title"[^>]*>(.*?)</span>')
    $d = [regex]::Match($Html, '(?is)<span\b[^>]*class="[^"]*\bjobdescription\b[^"]*"[^>]*>(.*?)(?=<div\b[^>]*class="[^"]*\b(?:joblayouttoken|applylink|buttontext)\b|</aside>|<div\b[^>]*id="footer"|</body>|$)')
    if (-not $t.Success -or -not $d.Success) { return $null }
    $title = Convert-HtmlToText $t.Groups[1].Value
    $text = Convert-HtmlToText $d.Groups[1].Value
    if ([string]::IsNullOrWhiteSpace($title) -or [string]::IsNullOrWhiteSpace($text)) { return $null }
    $locs = @()
    foreach ($g in [regex]::Matches($Html, '(?is)<span\b[^>]*class="jobGeoLocation"[^>]*>((?:\s*<span\b[^>]*>\s*</span>)*[^<]*)</span>')) {
        $one = ConvertTo-SuccessFactorsPlace (Convert-HtmlToText $g.Groups[1].Value)
        if ($one -and $locs -notcontains $one) { $locs += $one }
    }
    if (-not $locs) {
        $city = [regex]::Match($Html, '(?i)itemprop="addressLocality"[^>]*content="([^"]*)"').Groups[1].Value
        $st = [regex]::Match($Html, '(?i)itemprop="addressRegion"[^>]*content="([^"]*)"').Groups[1].Value
        $land = [regex]::Match($Html, '(?i)itemprop="addressCountry"[^>]*content="([^"]*)"').Groups[1].Value
        $one = ConvertTo-SuccessFactorsPlace ([Net.WebUtility]::HtmlDecode((@($city, $st, $land) | Where-Object { $_ }) -join ', '))
        if ($one) { $locs += $one }
    }
    foreach ($f in [regex]::Matches($Html, '(?is)class="joblayouttoken-label"[^>]*>(.*?)</span>\s*<span\b[^>]*data-careersite-propertyid="[^"]*"[^>]*>(.*?)</span>')) {
        if ((Convert-HtmlToText $f.Groups[1].Value) -match '(?i)\b(remote|hybrid)\b' -and (Convert-HtmlToText $f.Groups[2].Value) -match '^(?i)(fully\s+)?remote\b') {
            $locs = @('Remote') + $locs; break
        }
    }
    $posted = ConvertTo-SuccessFactorsDate ([regex]::Match($Html, '(?i)itemprop="datePosted"[^>]*content="([^"]*)"').Groups[1].Value)
    return @{ Title = $title; Content = $text; Location = ($locs -join ' | '); Posted = $posted }
}

function Get-SuccessFactorsSitemapPath {
    <# The posting paths a site's sitemap.xml names, in order, once per posting
       id. Only addresses on the site itself count. Pure. #>
    param([string]$Xml, [string]$Base)
    $out = @(); $seen = @{}
    foreach ($m in [regex]::Matches([string]$Xml, '(?i)<loc>\s*' + [regex]::Escape($Base) + '(/(?:[\w-]+/)?job/[^<\s]*?/(\d+)/?)\s*</loc>')) {
        if ($seen.ContainsKey($m.Groups[2].Value)) { continue }
        $seen[$m.Groups[2].Value] = $true
        $out += [Net.WebUtility]::HtmlDecode($m.Groups[1].Value)
    }
    return @($out)
}

function ConvertFrom-SuccessFactorsFeed {
    <# A site's sitemap.xml in its feed form, reduced to the same rows a search page
       gives, plus Content; empty for a sitemap that only lists addresses. A feed
       title ends with its place in brackets, which is taken off. Only postings on
       the site itself count, once per id. Pure. #>
    param([string]$Xml, [string]$Base)
    $out = [System.Collections.Generic.List[object]]::new()
    $seen = @{}
    foreach ($m in [regex]::Matches([string]$Xml, '(?s)<item>(.*?)</item>')) {
        # The text comes out first: it is the employer's, and could hold any tag.
        $item = $m.Groups[1].Value
        $d = [regex]::Match($item, '(?s)<description>\s*(?:<!\[CDATA\[(.*?)\]\]>|(.*?))\s*</description>')
        if ($d.Success) { $item = $item.Remove($d.Index, $d.Length) }
        $l = [regex]::Match($item, '(?i)<link>\s*' + [regex]::Escape($Base) + '(/(?:[\w-]+/)?job/[^<\s]*?/(\d+)/?)\s*</link>')
        if (-not $l.Success -or $seen.ContainsKey($l.Groups[2].Value)) { continue }
        $title = Convert-HtmlToText ([regex]::Match($item, '(?s)<title>(.*?)</title>').Groups[1].Value)
        $place = Convert-HtmlToText ([regex]::Match($item, '(?s)<g:location>(.*?)</g:location>').Groups[1].Value)
        if ($place -and $title.EndsWith(" ($place)", [StringComparison]::Ordinal)) { $title = $title.Substring(0, $title.Length - $place.Length - 3).Trim() }
        if ([string]::IsNullOrWhiteSpace($title)) { continue }
        $seen[$l.Groups[2].Value] = $true
        # The description is HTML, escaped once more to sit in the feed.
        $text = Convert-HtmlToText ([Net.WebUtility]::HtmlDecode($d.Groups[1].Value + $d.Groups[2].Value))
        $out.Add(@{ Id = $l.Groups[2].Value; Title = $title; Location = (ConvertTo-SuccessFactorsPlace $place); Posted = ''
                    Path = [Net.WebUtility]::HtmlDecode($l.Groups[1].Value); Content = $text })
    }
    return @($out)
}

function Get-SuccessFactorsJobs {
    param($Src)
    $base = Get-SuccessFactorsBase $Src
    $rows = [System.Collections.Generic.List[object]]::new()
    $seen = @{}
    $total = 0; $start = 0; $noText = 0; $answered = $false
    $how = 'search pages'
    try {
        for ($page = 1; $page -le 80; $page++) {
            if ($page -gt 1) { Start-Sleep -Milliseconds $script:Throttle }
            $r = ConvertFrom-SuccessFactorsList (Invoke-Html "$base/search/?q=&sortColumn=referencedate&sortDirection=desc&startrow=$start")
            $answered = $true
            if ($r.Total -gt $total) { $total = $r.Total }
            $gained = 0
            foreach ($j in $r.Jobs) {
                if ($seen.ContainsKey($j.Id)) { continue }
                $seen[$j.Id] = $true; $j['Content'] = ''; $rows.Add($j); $gained++
            }
            $start += $r.Jobs.Count
            # A page that adds nothing would only repeat itself.
            if ($gained -eq 0 -or ($total -gt 0 -and $start -ge $total)) { break }
        }
        if ($rows.Count -eq 0) { throw 'the search page has no posting rows' }
        if ($total -gt $rows.Count) {
            Write-Log "   SuccessFactors $($Src.Company): the site says $total postings but $($rows.Count) were read" 'WARN'
        }
    } catch {
        $why = $_.Exception.Message
        $map = ''
        try { $map = Invoke-Html "$base/sitemap.xml" }
        catch {
            if ($rows.Count -eq 0) { throw }
            Write-Log "   SuccessFactors $($Src.Company): the sitemap failed too ($($_.Exception.Message))" 'WARN'
        }
        $feed = @(ConvertFrom-SuccessFactorsFeed $map $base)
        if ($feed.Count -gt 0) {
            # A search page that answers without rows is another layout, not a fault.
            if ($rows.Count -gt 0 -or -not $answered) {
                Write-Log "   SuccessFactors $($Src.Company): the search page from row $start failed ($why); reading the site's job feed for the rest" 'WARN'
            }
            $how = "job feed ($($rows.Count) from search pages)"
            foreach ($j in $feed) {
                if ($seen.ContainsKey($j.Id)) { continue }
                $seen[$j.Id] = $true; $rows.Add($j)
            }
        } elseif ($rows.Count -gt 0) {
            Write-Log "   SuccessFactors $($Src.Company): the search page from row $start failed ($why); keeping the $($rows.Count) postings read so far" 'WARN'
        } else {
            $paths = @(Get-SuccessFactorsSitemapPath $map $base)
            $how = "sitemap and posting pages (failover), $($paths.Count) listed"
            if ($paths.Count -eq 0) { Write-Log "   SuccessFactors $($Src.Company): no postings on the search page ($why) or in the sitemap; check BaseUrl if the employer is hiring" 'WARN' }
            else { Write-Log "   SuccessFactors $($Src.Company): search failed ($why); reading the sitemap and posting pages instead" 'WARN' }
            if ($paths.Count -gt 200) { Write-Log "   SuccessFactors $($Src.Company): reading the first 200 of $($paths.Count) postings" 'WARN' }
            $failed = 0
            foreach ($path in @($paths | Select-Object -First 200)) {
                try {
                    $d = ConvertFrom-SuccessFactorsPage (Invoke-Html "$base$path")
                    if ($null -eq $d) { $noText++ }
                    else {
                        $rows.Add(@{ Id = [regex]::Match($path, '/(\d+)/?$').Groups[1].Value; Title = $d.Title; Location = $d.Location
                                     Posted = $d.Posted; Path = $path; Content = $d.Content })
                    }
                } catch {
                    $failed++
                    Write-Log "   SuccessFactors $($Src.Company): posting $path did not load: $($_.Exception.Message)" 'WARN'
                }
                Start-Sleep -Milliseconds $script:Throttle
            }
            if ($failed -gt 0) { $how += ", $failed did not load" }
        }
    }
    $out = @()
    foreach ($j in $rows) {
        $p = New-Posting -Source 'SuccessFactors' -Company $Src.Company -Title $j.Title `
                 -Location $j.Location -Url "$base$($j.Path)" -ReqId $j.Id -Posted $j.Posted -Content $j.Content
        $out += ($p | Add-Member -NotePropertyName DetailPath -NotePropertyValue "$base$($j.Path)" -PassThru)
    }
    if ($noText -gt 0) { Write-Log "   SuccessFactors $($Src.Company): skipped $noText posting page(s) with no title or text" 'WARN' }
    Write-Log ("   SuccessFactors {0}: {1} postings -- {2}" -f $Src.Company, $out.Count, $how)
    return $out
}

function Add-SuccessFactorsDetail {
    <# Text and every place from the posting's own page. The places replace a list
       row's "+1 more", so the location screen runs again after this. A posting from
       the job feed already has its text; its page adds the date and other places. #>
    param($Posting)
    try {
        $d = ConvertFrom-SuccessFactorsPage (Invoke-Html $Posting.DetailPath)
        if ($null -eq $d -and $Posting.Content) {
            Write-Log "   $($Posting.Company) / $($Posting.Title): its page could not be read, so the feed's text and place stand"
        } elseif ($null -eq $d) {
            Write-Log "  detail for $($Posting.Company) / $($Posting.Title) had no posting text in its page" 'WARN'
        } else {
            $Posting.Content = $d.Content
            if ($d.Location) { $Posting.Location = $d.Location }
            if ($d.Posted -and -not $Posting.Posted) { $Posting.Posted = $d.Posted }
            $Posting.Pay          = Get-PayRange $d.Content
            $Posting.Degree       = Get-DegreeFlag $Posting.Content
            $Posting.NeedsLicence = [bool](Test-LicenceRequired $Posting.Content)
        }
    } catch {
        Write-Log "  detail fetch failed for $($Posting.Company) / $($Posting.Title): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

# ---- Oracle -----------------------------------------------------------------
# An Oracle Cloud HCM career site, added 1.21.0. BaseUrl is the site's address up
# to its name: https://<pod>.fa.<region>.oraclecloud.com/hcmUI/CandidateExperience/
# en/sites/CX_1, or https://careers.<employer>.com/en/sites/<name> where the
# employer uses its own domain.
#
# The site is an app over a public REST API, and its page names the two things the
# API needs: the oraclecloud.com host and the site number. Neither can be taken
# from the address. An employer's own domain does not serve the API, and a site
# name used as the number is not refused: it answers with another list (921
# postings instead of 757 on the site where this was found).
#
# The list has the title, date and every place, 100 rows to a page; each
# survivor's detail call has the text and the employer's own fields.

function Get-OracleSite {
    <# A source's BaseUrl as @{ Page; Host; Name }: the site's address with any
       posting, search or query after the name cut off. Throws on anything else, so
       a bad entry fails loudly. Pure. #>
    param($Src)
    $b = ''
    if ($Src.ContainsKey('BaseUrl') -and $Src.BaseUrl) { $b = ([string]$Src.BaseUrl).Trim() }
    $m = [regex]::Match($b, '^(?i)https://([a-z0-9-]+(?:\.[a-z0-9-]+)+)(?::443)?((?:/hcmUI/CandidateExperience)?/[a-z]{2,3}(?:-[a-z0-9]{2,4})?/sites/([\w-]+))(?:[/?#]|$)')
    if (-not $m.Success) { throw "Oracle BaseUrl '$b' is not a career site address ending in /sites/<name>" }
    $h = $m.Groups[1].Value.ToLower()
    return @{ Page = "https://$h$($m.Groups[2].Value)"; Host = $h; Name = $m.Groups[3].Value }
}

function ConvertFrom-OracleSitePage {
    <# @{ Api; Number } from a career site's page, or $null when it does not name
       both. Only an oraclecloud.com host is accepted as the API. Pure. #>
    param([string]$Html)
    $n = [regex]::Match([string]$Html, '(?i)\bdata-sitenumber="([\w-]+)"')
    $a = [regex]::Match([string]$Html, '(?i)\bdata-apibaseurl="(https://[a-z0-9.-]+\.oraclecloud\.com)(?::443)?/?"')
    if (-not $n.Success -or -not $a.Success) { return $null }
    return @{ Api = $a.Groups[1].Value.ToLower(); Number = $n.Groups[1].Value }
}

function ConvertTo-OraclePlace {
    <# "Harborview, WM, United States" as "Harborview, WM". The country alone is
       kept, because it is the only place given. Pure. #>
    param([string]$Text)
    return (($Text -replace '\s+', ' ').Trim() -replace '(?i),\s*United States$', '')
}

function ConvertFrom-OracleList {
    <# One list reply reduced to @{ Jobs; Total; Step }: Jobs is @{ Id; Title;
       Location; Posted }, Step is how far to move for the next page. A site may
       serve fewer rows than it was asked for, so the row count is not the step.
       Returns $null when the reply is not a list. Pure. #>
    param($Reply)
    $item = Get-JsonValue $Reply 'items' | Where-Object { $null -ne $_ } | Select-Object -First 1
    if ($null -eq $item -or $item.PSObject.Properties.Name -notcontains 'TotalJobsCount') { return $null }
    $jobs = [System.Collections.Generic.List[object]]::new()
    foreach ($r in @(Get-JsonValue $item 'requisitionList')) {
        $id = [string](Get-JsonValue $r 'Id')
        $title = Convert-HtmlToText ([string](Get-JsonValue $r 'Title'))
        if (-not $id -or [string]::IsNullOrWhiteSpace($title)) { continue }
        $locs = @()
        foreach ($p in @(@([string](Get-JsonValue $r 'PrimaryLocation')) + @(Get-JsonValue $r 'secondaryLocations' | ForEach-Object { [string](Get-JsonValue $_ 'Name') }))) {
            $one = ConvertTo-OraclePlace $p
            if ($one -and $locs -notcontains $one) { $locs += $one }
        }
        if ([string](Get-JsonValue $r 'WorkplaceTypeCode') -eq 'ORA_REMOTE') { $locs = @('Remote') + $locs }
        $jobs.Add(@{ Id = $id; Title = $title; Location = ($locs -join ' | '); Posted = [string](Get-JsonValue $r 'PostedDate') })
    }
    $step = [int](Get-JsonValue $item 'Limit')
    if ($step -lt 1) { $step = [math]::Max(1, $jobs.Count) }
    return @{ Jobs = @($jobs); Total = [int]$item.TotalJobsCount; Step = $step }
}

function ConvertFrom-OracleDetail {
    <# One posting's detail reply reduced to @{ Content; Pay; Remote }, or $null when
       it has no text. The employer's own labelled fields go first, because pay and
       a remote or onsite answer often sit only there. The Internal... fields are
       left out: they are for the employer's staff. Pure. #>
    param($Reply)
    $item = Get-JsonValue $Reply 'items' | Where-Object { $null -ne $_ } | Select-Object -First 1
    if ($null -eq $item) { return $null }
    $text = @(foreach ($k in 'ExternalDescriptionStr', 'ExternalResponsibilitiesStr', 'ExternalQualificationsStr', 'CorporateDescriptionStr') {
        $one = Convert-HtmlToText ([string](Get-JsonValue $item $k))
        if ($one) { $one }
    })
    if ($text.Count -eq 0) {
        $one = Convert-HtmlToText ([string](Get-JsonValue $item 'ShortDescriptionStr'))
        if (-not $one) { return $null }
        $text = @($one)
    }
    $lines = @(); $pay = ''; $remote = ([string](Get-JsonValue $item 'WorkplaceTypeCode') -eq 'ORA_REMOTE')
    foreach ($f in @(Get-JsonValue $item 'requisitionFlexFields')) {
        $label = Convert-HtmlToText ([string](Get-JsonValue $f 'Prompt')); $value = Convert-HtmlToText ([string](Get-JsonValue $f 'Value'))
        if (-not $label -or -not $value) { continue }
        $lines += "${label}: $value"
        if (-not $pay -and $label -match '(?i)\b(pay|salary|compensation|wage)\b') { $pay = Get-PayRange $value }
        if ($label -match '(?i)\bremote\b' -and $value -match '^(?i)((fully|100%)\s+)?remote\b') { $remote = $true }
    }
    $study = Convert-HtmlToText ([string](Get-JsonValue $item 'StudyLevel'))
    if ($study) { $lines += "Education: $study" }
    return @{ Content = ((@($lines) + $text) -join "`n"); Pay = $pay; Remote = $remote }
}

function Get-OracleJobs {
    param($Src)
    $site = Get-OracleSite $Src
    $api = $null
    try {
        $api = ConvertFrom-OracleSitePage (Invoke-Html $site.Page)
        if ($null -eq $api) { throw 'the page does not name a site number and an oraclecloud.com host' }
    } catch {
        # The address stands in only where it carries the number itself.
        if ($site.Host -notlike '*.oraclecloud.com' -or $site.Name -cnotmatch '^CX(_\d+)?$') {
            throw "could not read the site number from $($site.Page): $($_.Exception.Message)"
        }
        Write-Log "   Oracle $($Src.Company): the career site page failed ($($_.Exception.Message)); using the number in its address, $($site.Name)" 'WARN'
        $api = @{ Api = "https://$($site.Host)"; Number = $site.Name }
    }
    $rest = "$($api.Api)/hcmRestApi/resources/latest"
    $rows = [System.Collections.Generic.List[object]]::new()
    $seen = @{}
    $total = 0; $start = 0; $whole = $true
    for ($page = 1; $page -le 200; $page++) {
        if ($page -gt 1) { Start-Sleep -Milliseconds $script:Throttle }
        try {
            $r = ConvertFrom-OracleList (Invoke-Utf8Json "$rest/recruitingCEJobRequisitions?onlyData=true&expand=requisitionList.secondaryLocations&finder=findReqs;siteNumber=$($api.Number),limit=100,offset=$start,sortBy=POSTING_DATES_DESC")
            if ($null -eq $r) { throw 'the reply is not a postings list' }
        } catch {
            if ($rows.Count -eq 0) { throw }
            $whole = $false
            Write-Log "   Oracle $($Src.Company): the list from row $start failed ($($_.Exception.Message)); keeping the $($rows.Count) postings read so far" 'WARN'
            break
        }
        if ($r.Total -gt $total) { $total = $r.Total }
        foreach ($j in $r.Jobs) {
            if ($seen.ContainsKey($j.Id)) { continue }
            $seen[$j.Id] = $true; $rows.Add($j)
        }
        $start += $r.Step
        if ($r.Jobs.Count -eq 0 -or $start -ge $total) { break }
    }
    # The count includes a few postings a site no longer serves, so only a real gap
    # is a warning.
    $short = $total - $rows.Count
    if ($whole -and $short -gt [math]::Max(10, [math]::Ceiling($total * 0.02))) {
        Write-Log "   Oracle $($Src.Company): the site says $total postings but $($rows.Count) were read" 'WARN'
    }
    $out = @()
    $pod = ($api.Api -replace '^https://', '') -replace '\.oraclecloud\.com$', ''
    # Every employer numbers from its own small series, so the pod goes in the id.
    foreach ($j in $rows) {
        $p = New-Posting -Source 'Oracle' -Company $Src.Company -Title $j.Title `
                 -Location $j.Location -Url "$($site.Page)/job/$($j.Id)" -ReqId "$pod/$($j.Id)" -Posted $j.Posted -Content ''
        $out += ($p | Add-Member -NotePropertyName DetailPath -NotePropertyValue "$rest/recruitingCEJobRequisitionDetails?expand=all&onlyData=true&finder=ById;Id=%22$($j.Id)%22,siteNumber=$($api.Number)" -PassThru)
    }
    Write-Log ("   Oracle {0}: {1} postings of {2} -- site {3} on {4}" -f $Src.Company, $out.Count, $total, $api.Number, $pod)
    return $out
}

function Add-OracleDetail {
    <# Text and pay from the posting's detail call. The employer's pay field wins
       over pay found in the text. #>
    param($Posting)
    try {
        $d = ConvertFrom-OracleDetail (Invoke-Utf8Json $Posting.DetailPath)
        if ($null -eq $d) {
            Write-Log "  detail for $($Posting.Company) / $($Posting.Title) had no posting text" 'WARN'
        } else {
            $Posting.Content = $d.Content
            if ($d.Remote -and $Posting.Location -notlike 'Remote*') { $Posting.Location = (@('Remote', $Posting.Location) | Where-Object { $_ }) -join ' | ' }
            $Posting.Pay          = if ($d.Pay) { $d.Pay } else { Get-PayRange $d.Content }
            $Posting.Degree       = Get-DegreeFlag $Posting.Content
            $Posting.NeedsLicence = [bool](Test-LicenceRequired $Posting.Content)
        }
    } catch {
        Write-Log "  detail fetch failed for $($Posting.Company) / $($Posting.Title): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

# ---- Eightfold ----------------------------------------------------------------
# An Eightfold career site, added 1.22.0. BaseUrl is https://<co>.eightfold.ai or
# the employer's own address for the same site, such as https://jobs.<employer>.com.
#
# Eightfold has two list addresses, and a site answers on one of them and refuses
# the other: /api/pcsx/search (seven of the eight sites looked at) and
# /api/apply/v2/jobs. Both need the employer's domain, which the site's page names.
# Both serve ten rows however many are asked for, and a big employer can have
# 20,000 postings open, so Locations and Queries in the source narrow the list on
# the site's side, the way the Microsoft source does.

function Get-EightfoldSite {
    <# A source's BaseUrl as https://<host>, any page after it cut off. Throws on
       anything else, so a bad entry fails loudly. Pure. #>
    param($Src)
    $b = ''
    if ($Src.ContainsKey('BaseUrl') -and $Src.BaseUrl) { $b = ([string]$Src.BaseUrl).Trim() }
    $m = [regex]::Match($b, '^(?i)https://([a-z0-9-]+(?:\.[a-z0-9-]+)+)(?::443)?(?:/careers)?(?:[/?#]|$)')
    if (-not $m.Success) { throw "Eightfold BaseUrl '$b' is not a career site address" }
    return "https://$($m.Groups[1].Value.ToLower())"
}

function ConvertFrom-EightfoldPage {
    <# The employer's domain, which both list addresses ask for, from the career
       site's page, or '' when the page names none. Pure. #>
    param([string]$Html)
    $m = [regex]::Match([System.Net.WebUtility]::HtmlDecode([string]$Html), '"domain"\s*:\s*"([\w-]+(?:\.[\w-]+)+)"')
    if ($m.Success) { return $m.Groups[1].Value.ToLower() }
    return ''
}

function Repair-EightfoldJson {
    <# A posting can carry two of the employer's fields whose names differ only by
       case, and ConvertFrom-Json refuses the whole reply over it on both editions.
       The second one gets a number on the end. Pure. #>
    param([string]$Text)
    $names = @{}
    $sb = [System.Text.StringBuilder]::new(); $at = 0
    foreach ($m in [regex]::Matches($Text, '(?<!\\)"(efcustom\w*)"(?=\s*:)')) {
        $k = $m.Groups[1].Value
        if (-not $names.ContainsKey($k)) { $names[$k] = 1; continue }
        $names[$k]++
        $null = $sb.Append($Text.Substring($at, $m.Index - $at)).Append('"' + $k + '_' + $names[$k] + '"')
        $at = $m.Index + $m.Length
    }
    return $sb.Append($Text.Substring($at)).ToString()
}

function ConvertTo-EightfoldPlace {
    <# One place as "City, State". Employers send their own site names: a trailing
       office code, a country or a postcode is dropped, and "Harborview US-WM,
       United States" and "US-WM-Harborview (1003)" are turned round. A second list
       after a bar holds more places, or N/A. Pure. #>
    param([string]$Text)
    $out = @()
    foreach ($part in ($Text -split '\s*\|\s*')) {
        $bits = @($part)
        if ($part -match '^\s*US-[A-Z]{2}-') { $bits = @($part -split ',\s*(?=US-[A-Z]{2}-)') }
        foreach ($b in $bits) {
            $t = ($b -replace '\s+', ' ').Trim()
            while ($t -cmatch '\s*[(\[][A-Z0-9 ,.-]+[)\]]$') { $t = $t.Substring(0, $t.Length - $Matches[0].Length) }
            $t = $t -replace '(?i)\s+Office( \([^)]*\))?$', '' -replace '^(?i)Home\s*-\s*', 'Remote - '
            if ($t -match '^(?i)(n/a)?$') { continue }
            $t = $t -replace '(?i)(?<=.),\s*(USA|United States( of America)?)(,\s*\d{5}(-\d{4})?)?$', ''
            # "US-WM-Harborview US-WM" names the state twice, so it goes first.
            $t = $t -creplace '^US-([A-Z]{2})-(.+) US-\1$', '$2, $1' -creplace '^US-([A-Z]{2})-(.+)$', '$2, $1' -creplace '^(.+?) US-([A-Z]{2})$', '$1, $2'
            if ($out -notcontains $t) { $out += $t }
        }
    }
    return ($out -join ' | ')
}

function ConvertFrom-EightfoldList {
    <# One list reply, from either address, reduced to @{ Jobs; Total; Count }: Jobs
       is @{ Id; Title; Location; Posted }, Count is the rows served, the step to the
       next page. Returns $null when the reply is not a list. Pure. #>
    param($Reply)
    $d = Get-JsonValue $Reply 'data'
    if ($null -eq $d) { $d = $Reply }
    if ($null -eq $d -or $d.PSObject.Properties.Name -notcontains 'positions' -or $d.PSObject.Properties.Name -notcontains 'count') { return $null }
    $rows = @($d.positions | Where-Object { $null -ne $_ })
    $jobs = foreach ($r in $rows) {
        $id = [string](Get-JsonValue $r 'id'); $title = Convert-HtmlToText ([string](Get-JsonValue $r 'name'))
        if (-not $id -or -not $title) { continue }
        $locs = @()
        foreach ($p in @(@(Get-JsonValue $r 'locations') + @(Get-JsonValue $r 'location') | Where-Object { $_ })) {
            $one = ConvertTo-EightfoldPlace ([string]$p)
            if ($one -and $locs -notcontains $one) { $locs += $one }
        }
        $work = "$(Get-JsonValue $r 'workLocationOption')$(Get-JsonValue $r 'work_location_option')"
        if ($work -like 'remote*' -and ($locs -join ' ') -notmatch '(?i)\bremote\b') { $locs = @('Remote') + $locs }
        $stamp = Get-JsonValue $r 'postedTs'
        if (-not $stamp) { $stamp = Get-JsonValue $r 't_create' }
        $posted = if ($stamp) { [datetimeoffset]::FromUnixTimeSeconds([int64]$stamp).ToString('yyyy-MM-dd') } else { '' }
        @{ Id = $id; Title = $title; Location = ($locs -join ' | '); Posted = $posted }
    }
    return @{ Jobs = @($jobs); Total = [int]$d.count; Count = $rows.Count }
}

function ConvertFrom-EightfoldDetail {
    <# One posting's detail reply reduced to @{ Content; Pay; Remote }, or $null when
       it has no text. The employer's own fields go first, because the pay range or a
       remote answer can sit only there. Pure. #>
    param($Reply)
    $d = Get-JsonValue $Reply 'data'
    if ($null -eq $d) { $d = $Reply }
    if ($null -eq $d) { return $null }
    $text = Convert-HtmlToText ([string](Get-JsonValue $d 'jobDescription'))
    if (-not $text) { $text = Convert-HtmlToText ([string](Get-JsonValue $d 'job_description')) }
    if (-not $text) { return $null }
    $lines = @(); $pay = ''; $remote = $false
    foreach ($f in @($d.PSObject.Properties | Where-Object { $_.Name -match '^efcustomText' })) {
        $value = Convert-HtmlToText ((@($f.Value) | Where-Object { $_ }) -join ', ')
        if (-not $value) { continue }
        $label = (($f.Name -replace '^efcustomText', '' -replace '_\d+$', '') -creplace '(?<=[a-z])(?=[A-Z])', ' ')
        $lines += "${label}: $value"
        # A field for Canada gives Canadian dollars, so it is shown but not used as pay.
        if (-not $pay -and $label -match '(?i)pay|salary|compensation|wage' -and $label -notmatch '(?i)canad') {
            # "19.75 to 23.40 USD" and "91,500-148,200" have no dollar sign, so they are
            # written the usual way. Bare numbers need cents or thousands: "5-7" is a grade.
            $m = [regex]::Match($value, '^\$?\s*([\d,]+(?:\.\d+)?)\s*(?:to|-)\s*\$?\s*([\d,]+(?:\.\d+)?)\s*(USD\b|$)')
            if ($m.Success -and ($m.Groups[3].Value -or ($m.Groups[1].Value -match '\.\d\d$|,\d{3}' -and $m.Groups[2].Value -match '\.\d\d$|,\d{3}'))) {
                $unit = if ([double]($m.Groups[2].Value -replace ',', '') -lt 1000) { ' per hour' } else { '' }
                $value = "`$$($m.Groups[1].Value) - `$$($m.Groups[2].Value)$unit"
            }
            $pay = Get-PayRange $value
        }
        if ($label -match '(?i)remote|work ?(site|category|place)' -and $value -match '^(?i)((fully|100%)\s+)?remote\b') { $remote = $true }
    }
    return @{ Content = ((@($lines) + $text) -join "`n"); Pay = $pay; Remote = $remote }
}

function ConvertFrom-EightfoldSitemap {
    <# The postings in a site map as @{ Id; Title; Url }. The address is all there is:
       its words are the title and the places run together. Pure. #>
    param([string]$Xml)
    $out = foreach ($m in [regex]::Matches([string]$Xml, '<loc>\s*(https://[^<\s]+/careers/job/(\d+)-([^<\s?]+))[^<]*</loc>')) {
        @{ Id = $m.Groups[2].Value; Url = $m.Groups[1].Value; Title = (([uri]::UnescapeDataString($m.Groups[3].Value) -replace '-+', ' ').Trim()) }
    }
    return @($out)
}

function Get-EightfoldSearch {
    <# One search, read page by page on one of the two addresses. Returns @{ Jobs;
       Total; Error }: Error is set when a page failed, with the rows before it kept. #>
    param([string]$Site, [string]$Domain, [string]$Kind, [string]$Query, [string]$Location)
    $path = if ($Kind -eq 'pcsx') { 'api/pcsx/search' } else { 'api/apply/v2/jobs' }
    $uri  = "$Site/$path`?domain=$Domain&sort_by=timestamp&query=$([uri]::EscapeDataString($Query))&location=$([uri]::EscapeDataString($Location))"
    $jobs = [System.Collections.Generic.List[object]]::new()
    $total = 0; $start = 0; $last = ''; $err = ''
    while ($start -lt $EightfoldMax) {
        if ($start) { Start-Sleep -Milliseconds $script:Throttle }
        try {
            $r = ConvertFrom-EightfoldList (Invoke-Utf8Json "$uri&start=$start")
            if ($null -eq $r) { throw 'the reply is not a postings list' }
        } catch { $err = $_.Exception.Message; break }
        $total = $r.Total
        if ($r.Count -eq 0) { break }
        # The same first row again means the site ignored the start position.
        $first = if ($r.Jobs.Count) { $r.Jobs[0].Id } else { '' }
        if ($first -and $first -eq $last) { $err = "the list did not move on from row $start"; break }
        $last = $first
        foreach ($j in $r.Jobs) { $jobs.Add($j) }
        $start += $r.Count
        if ($start -ge $total) { break }
    }
    return @{ Jobs = $jobs; Total = $total; Error = $err }
}

function Get-EightfoldJobs {
    param($Src)
    $site = Get-EightfoldSite $Src
    $domain = ''
    try {
        $domain = ConvertFrom-EightfoldPage (Invoke-Html "$site/careers")
        if (-not $domain) { throw 'the page names no employer domain' }
    } catch {
        # Domain in the source is only needed when the page can't be read.
        if (-not $Src.ContainsKey('Domain') -or -not $Src.Domain) { throw "could not read the employer's domain from $site/careers: $($_.Exception.Message)" }
        $domain = ([string]$Src.Domain).Trim().ToLower()
        Write-Log "   Eightfold $($Src.Company): the career site page failed ($($_.Exception.Message)); using the Domain in the source, $domain" 'WARN'
    }
    $queries = @(if ($Src.ContainsKey('Queries')) { @($Src.Queries) | Where-Object { $_ } }); if ($queries.Count -eq 0) { $queries = @('') }
    $places  = @(if ($Src.ContainsKey('Locations')) { @($Src.Locations) | Where-Object { $_ } }); if ($places.Count -eq 0) { $places = @('') }

    $seen = @{}; $rows = [System.Collections.Generic.List[object]]::new()
    $kinds = @('pcsx', 'v2'); $found = 0; $why = @()
    foreach ($q in $queries) {
        foreach ($loc in $places) {
            $name = (@($q, $loc) | Where-Object { $_ }) -join ', '
            if (-not $name) { $name = 'all postings' }
            $r = $null; $errs = @()
            foreach ($kind in $kinds) {
                Start-Sleep -Milliseconds $script:Throttle
                $r = Get-EightfoldSearch -Site $site -Domain $domain -Kind $kind -Query $q -Location $loc
                # Once an address answers, the other one is not asked again.
                if (-not $r.Error -or $r.Jobs.Count) { $kinds = @($kind); break }
                $errs += "$kind`: $($r.Error)"
            }
            if ($r.Error -and $r.Jobs.Count -eq 0) {
                $why += "$name ($($errs -join '; '))"
                continue
            }
            $found++
            if ($r.Error) { Write-Log "   Eightfold $($Src.Company): the list for $name stopped at $($r.Jobs.Count) of $($r.Total) ($($r.Error)); keeping what was read" 'WARN' }
            elseif ($r.Total -gt $EightfoldMax) { Write-Log "   Eightfold $($Src.Company): $($r.Total) postings for $name, only the newest $($r.Jobs.Count) read -- add Locations or Queries to the source to narrow it" 'WARN' }
            elseif ($r.Total - $r.Jobs.Count -gt [math]::Max(10, [math]::Ceiling($r.Total * 0.02))) { Write-Log "   Eightfold $($Src.Company): the site says $($r.Total) postings for $name but $($r.Jobs.Count) were read" 'WARN' }
            Write-Log "   Eightfold $($Src.Company): $($r.Jobs.Count) of $($r.Total) for $name"
            foreach ($j in $r.Jobs) { if (-not $seen.ContainsKey($j.Id)) { $seen[$j.Id] = $true; $rows.Add($j) } }
        }
    }

    $out = @()
    if ($found -eq 0) {
        # Failover: the site map lists every posting, but only by its address.
        $map = @()
        try { $map = @(ConvertFrom-EightfoldSitemap (Invoke-Html "$site/careers/sitemap.xml?domain=$domain")) }
        catch { Write-Log "   Eightfold $($Src.Company): the site map failed too ($($_.Exception.Message))" 'WARN' }
        if ($map.Count -eq 0) { throw "the postings list failed: $($why -join '; ')" }
        Write-Log "   Eightfold $($Src.Company): the postings list failed ($($why -join '; ')); using the site map's $($map.Count) addresses, with no text, pay or date" 'WARN'
        foreach ($j in $map) {
            $out += New-Posting -Source 'Eightfold' -Company $Src.Company -Title $j.Title -Location $j.Title -Url $j.Url -ReqId "$domain/$($j.Id)" -Posted '' -Content ''
        }
        return $out
    }
    if ($why.Count) { Write-Log "   Eightfold $($Src.Company): NOT COLLECTED this run: $($why -join '; ')" 'WARN' }

    foreach ($j in $rows) {
        $p = New-Posting -Source 'Eightfold' -Company $Src.Company -Title $j.Title -Location $j.Location `
                 -Url "$site/careers/job/$($j.Id)" -ReqId "$domain/$($j.Id)" -Posted $j.Posted -Content ''
        $detail = if ($kinds[0] -eq 'pcsx') { "$site/api/pcsx/position_details?position_id=$($j.Id)&domain=$domain" } else { "$site/api/apply/v2/jobs/$($j.Id)?domain=$domain" }
        $out += ($p | Add-Member -NotePropertyName DetailPath -NotePropertyValue $detail -PassThru)
    }
    return $out
}

function Add-EightfoldDetail {
    <# Text and pay from the posting's detail call. The employer's pay field wins
       over pay found in the text. #>
    param($Posting)
    try {
        $d = ConvertFrom-EightfoldDetail (Invoke-Utf8Json $Posting.DetailPath)
        if ($null -eq $d) {
            Write-Log "  detail for $($Posting.Company) / $($Posting.Title) had no posting text" 'WARN'
        } else {
            $Posting.Content = $d.Content
            if ($d.Remote -and $Posting.Location -notmatch '(?i)\bremote\b') { $Posting.Location = (@('Remote', $Posting.Location) | Where-Object { $_ }) -join ' | ' }
            $Posting.Pay          = if ($d.Pay) { $d.Pay } else { Get-PayRange $d.Content }
            $Posting.Degree       = Get-DegreeFlag $Posting.Content
            $Posting.NeedsLicence = [bool](Test-LicenceRequired $Posting.Content)
        }
    } catch {
        Write-Log "  detail fetch failed for $($Posting.Company) / $($Posting.Title): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

# ---- Taleo --------------------------------------------------------------------
# An Oracle Taleo career section, added 1.23.0. BaseUrl is the section's address:
# https://<co>.taleo.net/careersection/<section>. This is the older product that
# Oracle Cloud HCM (the Oracle provider) replaces, and the two share nothing.
#
# There are two kinds of section, told apart by the search page:
#   newer  the page names a portal number, and the list is JSON, 25 rows a page
#   older  the page carries its first rows in a hidden form field, and sending the
#          form back asks for the next page, 100 rows at a time
# Both kinds have the same posting page, which keeps its text in a hidden field
# too. The rows there are bare values in a row, and a list in the page's own script
# names them, so nothing depends on their position.

function Get-TaleoSection {
    <# A source's BaseUrl as @{ Base; Name; Section }: any page, posting or query
       after the section is cut off, and Name is the first part of the host. Throws
       on anything else, so a bad entry fails loudly. Taleo Business Edition
       (tbe.taleo.net) is another product. Pure. #>
    param($Src)
    $b = ''
    if ($Src.ContainsKey('BaseUrl') -and $Src.BaseUrl) { $b = ([string]$Src.BaseUrl).Trim() }
    $m = [regex]::Match($b, '^(?i)https://((?![a-z0-9.-]*\btbe\.taleo\.net)([a-z0-9-]+)(?:\.[a-z0-9-]+)+)(?::443)?/careersection/(?!rest(?:[/?#]|$))([\w-]+)(?:[/?#]|$)')
    if (-not $m.Success) { throw "Taleo BaseUrl '$b' is not a career section address, https://<co>.taleo.net/careersection/<section>" }
    return @{ Base = "https://$($m.Groups[1].Value.ToLower())/careersection"; Name = $m.Groups[2].Value.ToLower(); Section = $m.Groups[3].Value }
}

function Invoke-TaleoText {
    <# A Taleo reply as text, always read as UTF-8: the JSON names no charset, and
       Windows PowerShell 5.1 would take it as Latin-1 (see Invoke-Utf8Json). With
       -Body it is a POST, which is how Taleo's own pages search. The session keeps
       the cookie an older section needs to give its next page. #>
    param([string]$Uri, [string]$Body, [Microsoft.PowerShell.Commands.WebRequestSession]$WebSession)
    $p = @{ Uri = $Uri; UserAgent = $UserAgent; UseBasicParsing = $true }
    foreach ($k in $script:WebTimeout.Keys) { $p[$k] = $script:WebTimeout[$k] }
    if ($WebSession) { $p['WebSession'] = $WebSession }
    if ($Body) {
        $p['Method'] = 'Post'; $p['Body'] = [Text.Encoding]::UTF8.GetBytes($Body)
        $p['ContentType'] = if ($Body[0] -eq '{') { 'application/json' } else { 'application/x-www-form-urlencoded' }
        if ($Body[0] -eq '{') { $p['Headers'] = @{ tz = 'GMT-08:00' } }
    }
    $r = Invoke-WithRetry -Label (($Uri -split '\?')[0]) -Uri $Uri -Action { Invoke-WebRequest @p }
    return [Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray())
}

function ConvertTo-TaleoDate {
    <# "Dec 3, 2026", with or without a time, or "12/03/2026", as yyyy-MM-dd; '' for
       anything else. The pages are asked for in English, so month comes first. Pure. #>
    param([string]$Text)
    $t = (($Text -replace '\s+', ' ').Trim() -replace ',? \d{1,2}:\d{2}(:\d{2})?( [AP]M)?$', '')
    $d = [datetime]::MinValue
    if ([datetime]::TryParseExact($t, [string[]]@('MMM d, yyyy', 'M/d/yyyy', 'yyyy-MM-dd'), [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$d)) {
        return $d.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
    }
    return ''
}

function ConvertTo-TaleoPlace {
    <# Taleo writes a place from the outside in: "United States-Westmark-Harborview"
       becomes "Harborview, Westmark" and "WM-Harborview" becomes "Harborview, WM".
       A street number after the city is cut off.
       A place in another country is left as it is. "Multiple Locations" names no
       place, so it is '' until the posting's page gives them. Pure. #>
    param([string]$Text)
    $out = @()
    foreach ($p in ($Text -split ',\s*(?=[^,]+-)|\s*\|\s*')) {
        $t = ($p -replace '\s+', ' ').Trim()
        if (-not $t -or $t -match '^(?i)multiple locations$') { continue }
        $inside = $t -replace '^(?i)(US|USA|United States( of America)?)-(?=.)', ''
        if ($inside -cne $t) { $t = ($inside -replace '-\d.*$', '') -replace '^([^-]+)-(.+)$', '$2, $1' }
        else { $t = $t -creplace '^([A-Z]{2})-([^-]+)$', '$2, $1' }
        if ($out -notcontains $t) { $out += $t }
    }
    return ($out -join ' | ')
}

function New-TaleoSearch {
    <# What a newer section's own page sends to ask for one page of its list, newest
       first. Pure. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Builds a table in memory; changes nothing.')]
    param([string]$Word, [int]$Page = 1)
    return @{
        multilineEnabled = $false; pageNo = $Page
        sortingSelection = @{ sortBySelectionParam = '3'; ascendingSortingOrder = 'false' }
        fieldData = @{ fields = @{ KEYWORD = $Word; LOCATION = '' }; valid = $true }
        filterSelectionParam = @{ searchFilterSelections = @() }
        advancedSearchFiltersSelectionParam = @{ searchFilterSelections = @() }
    }
}

function ConvertFrom-TaleoList {
    <# One JSON list reply from a newer section, reduced to @{ Jobs; Total; Count }.
       The employer chooses the columns, and each row says which one is the title and
       which are places; the date is the one that reads as a date. Returns $null when
       the reply is not a list. Pure. #>
    param($Reply)
    if ($null -eq $Reply -or $Reply.PSObject.Properties.Name -notcontains 'requisitionList' -or $null -eq (Get-JsonValue $Reply 'pagingData')) { return $null }
    $rows = @($Reply.requisitionList | Where-Object { $null -ne $_ })
    $jobs = foreach ($r in $rows) {
        $col = @(Get-JsonValue $r 'column')
        $at = [int](Get-JsonValue $r 'linkedColumn')
        $where = @(Get-JsonValue $r 'locationsColumns' | Where-Object { $null -ne $_ } | ForEach-Object { [int]$_ })
        $id = [string](Get-JsonValue $r 'contestNo')
        $title = if ($at -lt $col.Count) { Convert-HtmlToText ([string]$col[$at]) } else { '' }
        if (-not $id -or -not $title) { continue }
        $locs = @(); $posted = ''
        for ($i = 0; $i -lt $col.Count; $i++) {
            $text = [string]$col[$i]
            if ($where -contains $i) {
                # A place column is itself a JSON list: ["US-WM-Harborview"].
                $names = @($text)
                if ($text -match '^\s*\[') { try { $names = @($text | ConvertFrom-Json | ForEach-Object { $_ }) } catch { Write-Verbose "place column kept as text: $($_.Exception.Message)" } }
                foreach ($n in $names) { $one = ConvertTo-TaleoPlace ([string]$n); if ($one -and $locs -notcontains $one) { $locs += $one } }
            } elseif ($i -ne $at -and -not $posted) { $posted = ConvertTo-TaleoDate $text }
        }
        @{ Id = $id; Title = $title; Location = ($locs -join ' | '); Posted = $posted }
    }
    return @{ Jobs = @($jobs); Total = [int](Get-JsonValue $Reply.pagingData 'totalCount'); Count = $rows.Count }
}

function Get-TaleoField {
    <# The hidden fields of a Taleo page's form, name to value, in page order. Pure. #>
    param([string]$Html)
    $f = [ordered]@{}
    foreach ($m in [regex]::Matches([string]$Html, '(?i)<input\b[^>]*>')) {
        $t = $m.Value
        if ($t -notmatch '(?i)\btype="hidden"' -or $t -notmatch '(?i)\bname="([^"]+)"') { continue }
        $k = $Matches[1]
        $f[$k] = if ($t -match '(?i)\bvalue="([^"]*)"') { [System.Net.WebUtility]::HtmlDecode($Matches[1]) } else { '' }
    }
    return $f
}

function Get-TaleoName {
    <# The names of the values in one row, and the page elements they fill, as
       @{ Field; Element }, from the page's own script. Pure. #>
    param([string]$Html)
    # A page has several element lists; the one that belongs is just before the names.
    $m = [regex]::Match([string]$Html, "_hles:\s*\[([^\]]*)\]\s*,\s*_hlid:\s*\[([^\]]*)\]")
    $list = { param($Text) foreach ($x in [regex]::Matches($Text, "'([^']*)'")) { $x.Groups[1].Value } }
    return @{ Field = @(& $list $m.Groups[2].Value | ForEach-Object { $_ -replace '^reqlistitem\.', '' }); Element = @(& $list $m.Groups[1].Value) }
}

function ConvertFrom-TaleoHistory {
    <# The rows held in a page's initialHistory field or in a paging reply: groups
       split by !$!, values by !|!, each value percent-encoded with a backslash before
       a colon. The rows are the group whose length is a whole number of rows. Returns
       a list of name-to-value tables; the first value for a name that has one wins.
       Values that are HTML start with !*!, which is kept. Pure. #>
    param([string]$Text, [string[]]$Name)
    $out = [System.Collections.Generic.List[object]]::new()
    if (-not $Name.Count) { return @() }
    foreach ($group in @(($Text -replace '!%24!', '!$!') -split '!\$!' | Select-Object -Skip 1)) {
        $v = @($group -split '!\|!')
        if ($v.Count -lt $Name.Count -or $v.Count % $Name.Count) { continue }
        for ($at = 0; $at -lt $v.Count; $at += $Name.Count) {
            $row = @{ Values = [string[]]::new($Name.Count) }
            for ($i = 0; $i -lt $Name.Count; $i++) {
                $x = $v[$at + $i]
                try { $x = [uri]::UnescapeDataString($x) } catch { Write-Verbose "value kept as sent: $($_.Exception.Message)" }
                $x = $x -replace '\\(.)', '$1'
                $row.Values[$i] = $x
                if (-not $row.ContainsKey($Name[$i]) -or -not $row[$Name[$i]]) { $row[$Name[$i]] = $x }
            }
            $out.Add($row)
        }
        break
    }
    return @($out)
}

function ConvertFrom-TaleoRow {
    <# Rows of an older section's list as @{ Id; Title; Location; Posted }. Pure. #>
    param([object[]]$Row)
    $get = { param($r, $k) if ($r.ContainsKey($k)) { [string]$r[$k] } else { '' } }
    $jobs = foreach ($r in @($Row | Where-Object { $_ })) {
        $title = Convert-HtmlToText (& $get $r 'title')
        # The job number can be left off the list, but the apply link's text has it.
        $id = (& $get $r 'contestnumber').Trim()
        if (-not $id -and (& $get $r 'applyemailsubjectapplication') -match '\(Job Number: ([^)]+)\)\s*$') { $id = $Matches[1].Trim() }
        if (-not $id -or -not $title) { continue }
        $place = & $get $r 'basiclocations'; if (-not $place) { $place = & $get $r 'primarylocation' }
        @{ Id = $id; Title = $title; Location = (ConvertTo-TaleoPlace $place); Posted = (ConvertTo-TaleoDate (& $get $r 'postingdate')) }
    }
    return @($jobs)
}

function Get-TaleoPay {
    <# Pay from a posting's own fields, or ''. Minimum and maximum salary come as bare
       numbers with the unit in a third field, and some employers keep one figure in a
       field of their own, "$61,000.00/year". A posting in Canada is left out, because
       the number would be Canadian dollars. Pure. #>
    param([hashtable]$Row)
    $get = { param($k) if ($Row.ContainsKey($k)) { ([string]$Row[$k]).Trim() } else { '' } }
    if ((& $get 'primarylocation') -match '(?i)\bcanada\b|^CA-[^-]+-') { return '' }
    $num = '^\$?\s?(\d[\d,]*(?:\.\d+)?)$'
    $amounts = @(foreach ($k in 'payvalue', 'minimumsalary', 'maximumsalary') {
        if ((& $get $k) -match $num) { $n = $Matches[1]; if ([double]::Parse(($n -replace ',', ''), [Globalization.CultureInfo]::InvariantCulture) -gt 0) { "`$$n" } }
    }) | Select-Object -Unique
    if (@($amounts).Count) {
        $unit = switch -Regex (& $get 'payfrequencybasis') { '(?i)hour' { ' per hour' } '(?i)month' { ' per month' } '(?i)week' { ' per week' } '(?i)year|annual' { ' per year' } default { '' } }
        return ((@($amounts) -join ' - ') + $unit)
    }
    foreach ($k in @($Row.Keys | Where-Object { $_ -match '^G\d+$' } | Sort-Object)) {
        $v = & $get $k
        if ($v -match '^(\$\s?\d[\d,]*(?:\.\d+)?)\s*(?:/|per )\s*(year|yr|hour|hr|month)$') { return ($Matches[1] + ' per ' + ($Matches[2] -replace '^yr$', 'year' -replace '^hr$', 'hour')) }
        if ($v.Length -le 80 -and $v -match '^\$') { $r = Get-PayRange $v; if ($r) { return $r } }
    }
    return ''
}

function ConvertFrom-TaleoPage {
    <# A posting's page reduced to @{ Title; Location; Posted; Content; Pay }, or $null
       when it has no text. The page is walked in order: a heading labels the values
       after it, so the employer's own fields keep their names. Pure. #>
    param([string]$Html)
    $names = Get-TaleoName $Html
    $form = Get-TaleoField $Html
    if (-not $names.Field.Count -or -not $form.Contains('initialHistory')) { return $null }
    $rows = @(ConvertFrom-TaleoHistory $form['initialHistory'] $names.Field)
    if ($rows.Count -eq 0) { return $null }
    $row = $rows[0]
    $get = { param($k) if ($row.ContainsKey($k)) { [string]$row[$k] } else { '' } }
    $at = @{}
    for ($i = 0; $i -lt [math]::Min($names.Element.Count, $names.Field.Count); $i++) { $at[$names.Element[$i]] = $i }
    $short = @(); $long = @(); $label = ''; $line = @(); $body = $false
    $flush = { if ($line.Count) { $t = $line -join ' '; if ($label) { "${label}: $t" } elseif ($t.Length -gt 3) { $t } } }
    foreach ($m in [regex]::Matches($Html, '(?is)<span\b([^>]*)>(.*?)</span>')) {
        $tag = $m.Groups[1].Value
        if ($tag -match '(?i)class="subtitle"') {
            $short += @(& $flush); $line = @()
            $label = Convert-HtmlToText $m.Groups[2].Value
            continue
        }
        if ($tag -notmatch '(?i)id="[\w-]+\.([\w-]+)"' -or -not $at.ContainsKey($Matches[1])) { continue }
        $i = $at[$Matches[1]]
        if ($tag -notmatch '(?i)class="text"') { continue }
        $value = $row.Values[$i]
        if ($names.Field[$i] -match '^(title|no|contestnumber|applyonlinejobdesc|referjobdesc)$|jobcart') { continue }
        $isHtml = $value.StartsWith('!*!')
        $value = Convert-HtmlToText ($value -replace '^!\*!', '')
        if (-not $value) { continue }
        if ($isHtml -or $value.Length -gt 200) { $long += $(if ($label -and -not $line.Count) { "$label`n$value" } else { $value }); $body = $true }
        else { $line += $value }
    }
    $short += @(& $flush)
    if (-not $body) { return $null }
    $place = ConvertTo-TaleoPlace ((@((& $get 'primarylocation'), (& $get 'otherlocations')) | Where-Object { $_ }) -join ' | ')
    return @{ Title = (Convert-HtmlToText (& $get 'title')); Location = $place; Posted = (ConvertTo-TaleoDate (& $get 'postingdate'))
              Content = ((@($short) + @($long)) -join "`n"); Pay = (Get-TaleoPay $row) }
}

function Get-TaleoSitemapId {
    <# The job numbers in a career section's site map, once each. Pure. #>
    param([string]$Xml)
    $ids = foreach ($m in [regex]::Matches([string]$Xml, '(?i)/jobdetail\.ftl\?(?:[^<\s]*?(?:&amp;|&))?job=([^&<\s]+)')) { [uri]::UnescapeDataString($m.Groups[1].Value) }
    return @($ids | Select-Object -Unique)
}

function Read-TaleoList {
    <# Every page of one search. Returns @{ Jobs; Total; Error }: Error is set when a
       page failed, with the rows before it kept. -First is an older section's search
       page, whose form is sent back for each later page. #>
    param([hashtable]$Site, [string]$Portal, [string]$First, [string]$Word, $Session)
    $jobs = [System.Collections.Generic.List[object]]::new(); $seen = @{}
    $total = 0; $served = 0; $err = ''; $names = @(); $form = [ordered]@{}
    for ($page = 1; $served -lt $TaleoMax; $page++) {
        try {
            if ($Portal) {
                Start-Sleep -Milliseconds $script:Throttle
                $r = ConvertFrom-TaleoList (Invoke-TaleoText "$($Site.Base)/rest/jobboard/searchjobs?lang=en&portal=$Portal" -Body (New-TaleoSearch $Word $page | ConvertTo-Json -Depth 6 -Compress) -WebSession $Session | ConvertFrom-Json)
                if ($null -eq $r) { throw 'the reply is not a postings list' }
                $total = $r.Total; $rows = $r.Jobs; $count = $r.Count
            } else {
                if ($page -eq 1) {
                    $form = Get-TaleoField $First; $names = (Get-TaleoName $First).Field
                    $raw = @(ConvertFrom-TaleoHistory $form['initialHistory'] $names)
                    if ($form.Contains('listRequisition.nbElements')) { $null = [int]::TryParse($form['listRequisition.nbElements'], [ref]$total) }
                    if ($raw.Count -eq 0 -and $total -gt 0) { throw 'the rows in the search page could not be read' }
                    # What the page's own script fills in to ask for more. The form has some of
                    # these already, empty, and a second copy of one gets HTTP 500. The order
                    # (10, by date) has to be sent, or the pages come in another one.
                    foreach ($k in 'initialHistory', 'initialHistoryOld') { $form.Remove($k) }
                    $send = @{ 'listRequisition.size' = '100'; dropListSize = '100'; dropSortBy = '10'; ftlcompid = 'rlPager'; jsfCmdId = 'rlPager'
                               ftlinterfaceid = 'requisitionListInterface'; ftlcompclass = 'PagerComponent'; ftlcallback = 'ftlPager_processResponse'; ftlajaxid = 'ftlx1' }
                    foreach ($k in $send.Keys) { $form[$k] = $send[$k] }
                } else {
                    # The rows in the page are the first ten or so, so this starts again at 1.
                    Start-Sleep -Milliseconds $script:Throttle
                    $form['rlPager.currentPage'] = "$($page - 1)"
                    $body = @($form.Keys | ForEach-Object { [uri]::EscapeDataString($_) + '=' + [uri]::EscapeDataString([string]$form[$_]) }) -join '&'
                    $raw = @(ConvertFrom-TaleoHistory (Invoke-TaleoText "$($Site.Base)/$($Site.Section)/jobsearch.ajax" -Body $body -WebSession $Session) $names)
                }
                $rows = @(ConvertFrom-TaleoRow $raw); $count = $raw.Count
            }
        } catch { $err = $_.Exception.Message; break }
        if ($count -eq 0) { break }
        $gained = 0
        foreach ($j in $rows) { if (-not $seen.ContainsKey($j.Id)) { $seen[$j.Id] = $true; $jobs.Add($j); $gained++ } }
        $served = if ($Portal) { $served + $count } else { $jobs.Count }
        if ($rows.Count -and -not $gained) {
            # Past its end an older section sends its last page again, which is no error.
            if ($Portal) { $err = "the list did not move on from page $page" }
            break
        }
        if ($served -ge $total) { break }
    }
    return @{ Jobs = $jobs; Total = $total; Error = $err }
}

function Read-TaleoPosting {
    <# Postings read from their own pages, for job numbers that came from the site
       map. Returns @{ Postings; Bad }: Bad counts the pages with nothing to read, and
       three of those before any good one end it, because a section that is down
       answers every posting the same way. #>
    param($Src, [hashtable]$Site, [string[]]$Id, $Session)
    $out = [System.Collections.Generic.List[object]]::new(); $bad = 0
    foreach ($n in $Id) {
        Start-Sleep -Milliseconds $script:Throttle
        $url = Get-TaleoLink $Site $n; $d = $null
        try { $d = ConvertFrom-TaleoPage (Invoke-TaleoText $url -WebSession $Session) }
        catch { Write-Log "   Taleo $($Src.Company): posting $n did not load: $($_.Exception.Message)" 'WARN' }
        if ($null -eq $d -or -not $d.Title) { $bad++; if ($bad -ge 3 -and $out.Count -eq 0) { break }; continue }
        $p = New-Posting -Source 'Taleo' -Company $Src.Company -Title $d.Title -Location $d.Location -Url $url -ReqId "$($Site.Name)/$n" -Posted $d.Posted -Content $d.Content
        if ($d.Pay) { $p.Pay = $d.Pay }
        $out.Add($p)
    }
    return @{ Postings = $out; Bad = $bad }
}

function Get-TaleoLink {
    <# A posting's address in its career section. Pure. #>
    param([hashtable]$Site, [string]$Id)
    return "$($Site.Base)/$($Site.Section)/jobdetail.ftl?job=$([uri]::EscapeDataString($Id))&lang=en"
}

function Get-TaleoJobs {
    param($Src)
    $site = Get-TaleoSection $Src
    $who = "   Taleo $($Src.Company)"
    $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
    $map = { @(Get-TaleoSitemapId (Invoke-TaleoText "$($site.Base)/sitemap.jss?portalCode=$($site.Section)&lang=en" -WebSession $session)) }
    $rows = [System.Collections.Generic.List[object]]::new(); $seen = @{}; $why = @(); $found = 0; $gap = ''
    try {
        $page = Invoke-TaleoText "$($site.Base)/$($site.Section)/jobsearch.ftl?lang=en" -WebSession $session
        $portal = [regex]::Match($page, '(?i)\bportalNo["'']?\s*:\s*["'']?(\d{6,})').Groups[1].Value
        if (-not $portal -and -not (Get-TaleoField $page).Contains('initialHistory')) {
            throw $(if ($page -match '(?i)career section unavailable') { 'Taleo says the career section is unavailable' } else { 'the page is not a Taleo job search' })
        }
        $words = @(if ($Src.ContainsKey('Queries')) { @($Src.Queries) | Where-Object { $_ } })
        if ($words.Count -and -not $portal) { Write-Log "$who`: an older career section has no word search here, so Queries is not used and every posting is read" }
        if (-not $words.Count -or -not $portal) { $words = @('') }
        foreach ($w in $words) {
            $name = if ($w) { $w } else { 'all postings' }
            $r = Read-TaleoList -Site $site -Portal $portal -First $page -Word $w -Session $session
            if ($r.Error -and $r.Jobs.Count -eq 0) { $why += "$name ($($r.Error))"; continue }
            $found++
            if ($r.Error) { Write-Log "$who`: the list for $name stopped at $($r.Jobs.Count) of $($r.Total) ($($r.Error)); keeping what was read" 'WARN' }
            elseif ($r.Total -gt $TaleoMax) { Write-Log "$who`: $($r.Total) postings for $name, only the newest $($r.Jobs.Count) read -- add Queries to the source to narrow it" 'WARN' }
            elseif ($r.Total - $r.Jobs.Count -gt [math]::Max(10, [math]::Ceiling($r.Total * 0.02))) {
                $gap = "the site says $($r.Total) postings for $name but its list gave $($r.Jobs.Count)"
                if ($w) { Write-Log "$who`: $gap" 'WARN' }
            }
            Write-Log "$who`: $($r.Jobs.Count) of $($r.Total) for $name"
            foreach ($j in $r.Jobs) { if (-not $seen.ContainsKey($j.Id)) { $seen[$j.Id] = $true; $rows.Add($j) } }
        }
    } catch { $why += $_.Exception.Message }

    $out = @()
    if ($found -eq 0) {
        # Failover: the site map lists job numbers only, so each posting's page is read.
        $ids = @()
        try { $ids = @(& $map) } catch { Write-Log "$who`: the site map failed too ($($_.Exception.Message))" 'WARN' }
        if ($ids.Count -eq 0) { throw "the postings list failed: $($why -join '; ')" }
        Write-Log "$who`: the postings list failed ($($why -join '; ')); reading the postings in the site map instead, $([math]::Min(200, $ids.Count)) of $($ids.Count)" 'WARN'
        $r = Read-TaleoPosting $Src $site @($ids | Select-Object -First 200) $session
        if ($r.Postings.Count -eq 0) { throw "the postings list failed: $($why -join '; '), and the postings can't be read either" }
        if ($r.Bad) { Write-Log "$who`: $($r.Bad) posting page(s) had no text to read" 'WARN' }
        return @($r.Postings)
    }
    if ($why.Count) { Write-Log "$who`: NOT COLLECTED this run: $($why -join '; ')" 'WARN' }

    foreach ($j in $rows) {
        $p = New-Posting -Source 'Taleo' -Company $Src.Company -Title $j.Title -Location $j.Location `
                 -Url (Get-TaleoLink $site $j.Id) -ReqId "$($site.Name)/$($j.Id)" -Posted $j.Posted -Content ''
        $out += ($p | Add-Member -NotePropertyName DetailPath -NotePropertyValue $p.Url -PassThru)
    }
    if ($gap -and $words.Count -eq 1 -and -not $words[0]) {
        # Some lists leave out postings that are open, and count more than they serve.
        # The site map says which, and their own pages are read.
        $ids = @()
        try { $ids = @(& $map) } catch { Write-Verbose "no site map to check against: $($_.Exception.Message)" }
        $extra = @($ids | Where-Object { -not $seen.ContainsKey($_) })
        if ($ids.Count -eq 0) { Write-Log "$who`: $gap, and there is no site map to check it against" 'WARN' }
        elseif ($extra.Count -eq 0) { Write-Log "$who`: $gap, which is every posting in the site map" }
        else {
            $r = Read-TaleoPosting $Src $site @($extra | Select-Object -First 200) $session
            $level = if ($extra.Count -gt 200) { 'WARN' } else { 'INFO' }
            Write-Log "$who`: $gap. The site map has $($extra.Count) more, and $($r.Postings.Count) of them could be read" $level
            $out += @($r.Postings)
        }
    }
    return $out
}

function Add-TaleoDetail {
    <# Text, pay and every place from the posting's own page. The employer's pay
       fields win over pay found in the text. #>
    param($Posting)
    try {
        $d = ConvertFrom-TaleoPage (Invoke-TaleoText $Posting.DetailPath)
        if ($null -eq $d) {
            Write-Log "  detail for $($Posting.Company) / $($Posting.Title) had no posting text in its page" 'WARN'
        } else {
            $Posting.Content = $d.Content
            if ($d.Location) { $Posting.Location = $d.Location }
            if ($d.Posted -and -not $Posting.Posted) { $Posting.Posted = $d.Posted }
            $Posting.Pay          = if ($d.Pay) { $d.Pay } else { Get-PayRange $d.Content }
            $Posting.Degree       = Get-DegreeFlag $Posting.Content
            $Posting.NeedsLicence = [bool](Test-LicenceRequired $Posting.Content)
        }
    } catch {
        Write-Log "  detail fetch failed for $($Posting.Company) / $($Posting.Title): $($_.Exception.Message)" 'WARN'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

# ============================================================================
#  MAIN
# ============================================================================

function Complete-Run {
    <# Writes the closing summary. Exit code is what Task Scheduler shows as
       Last Run Result: 0 clean, 1 completed with warnings or provider failures,
       2 aborted. #>
    param([switch]$Fatal)
    $mins = [math]::Round(((Get-Date) - $script:RunStart).TotalMinutes, 1)
    Write-Log ('-' * 62)
    Write-Log "Finished in $mins min. Warnings: $($script:RunWarnings). Errors: $($script:RunErrors)."
    Write-Log "Log: $($script:LogFile)"
    $script:ExitCode = if ($Fatal) { 2 }
                       elseif ($script:RunErrors -gt 0) { 1 }
                       elseif ($script:RunWarnings -gt 0) { 1 }
                       else { 0 }
    Write-Log "Exit code $($script:ExitCode)  (0 clean, 1 completed with warnings or provider failures, 2 aborted)"
}

# Any terminating error not already handled lands here: it gets logged, the run is
# closed properly, and Task Scheduler sees exit code 2 rather than a silent stop.
trap {
    Write-Log "UNHANDLED: $($_.Exception.Message)" 'ERROR'
    if ($_.ScriptStackTrace) { Write-Log $_.ScriptStackTrace 'ERROR' }
    Complete-Run -Fatal
    exit $script:ExitCode
}

# --- resolve the output root FIRST, and never depend on the working directory ---
# A scheduled task with a bad "Start in", or one running under a profile where
# USERPROFILE differs, must fail loudly here rather than quietly writing a Sweeps
# folder somewhere nobody looks.
$rootOk   = $false
try { $rootOk = Test-Path -LiteralPath $OutputRoot -PathType Container } catch { Write-Verbose "output root not testable, treated as missing: $($_.Exception.Message)" }

if (-not $rootOk) {
    Open-FallbackLog $logStamp $sweepHome
    Write-Log ('=' * 62)
    Write-Log "OutputRoot does not exist or is not a folder: $OutputRoot" 'ERROR'
    Write-Log "Current directory is $((Get-Location).Path) -- note the script does not use it." 'ERROR'
    Write-Log "Pass -OutputRoot explicitly, or check the scheduled task's Start in value." 'ERROR'
    Complete-RunEarly
    exit 2
}

$sweepDir = Join-Path $OutputRoot 'Sweeps'
if (-not (Test-Path $sweepDir)) { New-Item -ItemType Directory -Path $sweepDir -Force | Out-Null }
$stateFile = Join-Path $sweepDir '_seen.json'
$appliedFile = Join-Path $sweepDir '_applied.txt'

# --- logging ---------------------------------------------------------------
$logDir = Join-Path $sweepDir 'logs'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
$script:LogFile = Join-Path $logDir ("sweep-{0}.log" -f $logStamp)


Write-Log ('=' * 62)
Write-Log "Job sweep $JobSweepVersion starting. Host PS $($PSVersionTable.PSVersion). DryRun=$($DryRun.IsPresent) SkipDetail=$($SkipDetail.IsPresent) Source=$(if($Source){$Source}else{'all'})"
Write-Log "Output root: $OutputRoot"

# prune old logs so the folder does not grow without bound
try {
    Get-ChildItem -Path $logDir -Filter 'sweep-*.log' -ErrorAction Stop |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$LogRetentionDays) } |
        Remove-Item -Force -ErrorAction SilentlyContinue
} catch { Write-Verbose "old logs not pruned: $($_.Exception.Message)" }

$seen = @{}
if (Test-Path $stateFile) {
    try {
        $raw = Get-Content $stateFile -Raw | ConvertFrom-Json
        foreach ($p in $raw.PSObject.Properties) { $seen[$p.Name] = $p.Value }
    } catch { Write-Log "Could not read state file; treating every posting as new. $($_.Exception.Message)" 'WARN' }
}
Write-Log "State: $(Get-SeenCount $seen) requisitions previously seen."

# Applied list, added 2026-11-24 (1.16.0). Optional: no file means no list. A file
# that exists but cannot be read is a WARN, never a reason to stop the sweep.
$applied = Read-AppliedList @()
if (Test-Path -LiteralPath $appliedFile) {
    try {
        $applied = Read-AppliedList @(Get-Content -LiteralPath $appliedFile -ErrorAction Stop)
        Write-Log "Applied list: $($applied.Keys.Count) keys and $($applied.Urls.Count) URLs."
        foreach ($b in $applied.Bad) { Write-Log "   _applied.txt line not used (not a URL or Source|ReqId): $b" 'WARN' }
    } catch { Write-Log "Could not read _applied.txt; no applied list this run. $($_.Exception.Message)" 'WARN' }
}

$sources = $Config.Sources
if ($Source) {
    $sources = @($sources | Where-Object { $_.Provider -eq $Source })
    # A -Source that matches nothing used to end as "No postings retrieved", which
    # reads like a quiet week. Say what is actually wrong.
    if ($sources.Count -eq 0) {
        Write-Log "No source in the profile uses Provider '$Source'. Add one to Sources in your local profile." 'ERROR'
        Complete-Run; exit $script:ExitCode
    }
}

$all = @()
foreach ($src in $sources) {
    Write-Log "-> $($src.Provider) : $($src.Company)" 'STEP'
    $script:Throttle = if ($src.ContainsKey('ThrottleMs')) { [int]$src.ThrottleMs } else { $PolitenessMs }
    try {
        $got = @()
        switch ($src.Provider) {
            'Greenhouse' { $got = @(Get-GreenhouseJobs $src) }
            'Lever'      { $got = @(Get-LeverJobs      $src) }
            'Workday'    { $got = @(Get-WorkdayJobs    $src) }
            'Microsoft'  { $got = @(Get-MicrosoftJobs  $src) }
            'ADP'        { $got = @(Get-AdpJobs        $src) }
            'iCIMS'      { $got = @(Get-IcimsJobs      $src) }
            'UltiPro'    { $got = @(Get-UltiProJobs    $src) }
            'Dayforce'   { $got = @(Get-DayforceJobs   $src) }
            'Rippling'   { $got = @(Get-RipplingJobs   $src) }
            'Paylocity'  { $got = @(Get-PaylocityJobs  $src) }
            'ApplicantPro' { $got = @(Get-ApplicantProJobs $src) }
            'SmartRecruiters' { $got = @(Get-SmartRecruitersJobs $src) }
            'Ashby'      { $got = @(Get-AshbyJobs      $src) }
            'Jobvite'    { $got = @(Get-JobviteJobs    $src) }
            'SuccessFactors' { $got = @(Get-SuccessFactorsJobs $src) }
            'Oracle'    { $got = @(Get-OracleJobs $src) }
            'Eightfold' { $got = @(Get-EightfoldJobs $src) }
            'Taleo'     { $got = @(Get-TaleoJobs $src) }
        }
        Write-Log "   $($got.Count) postings"
        $scope = Get-PostingScope $src
        if ($scope) { foreach ($p in $got) { $p.Scope = $scope; $p.Key = Get-PostingKey $p } }
        $all += $got
    } catch {
        Write-Log "   FAILED $($src.Company): $($_.Exception.Message)" 'ERROR'
    }
    Start-Sleep -Milliseconds $script:Throttle
}

if (@($script:MicrosoftRetry).Count -gt 0) {
    try { $all += @(Invoke-MicrosoftRetryPass $script:MicrosoftRetry) }
    catch { Write-Log "   Microsoft retry pass FAILED: $($_.Exception.Message)" 'ERROR' }
}

if ($all.Count -eq 0) { Write-Log 'No postings retrieved. Nothing to do.' 'WARN'; Complete-Run; exit $script:ExitCode }

# --- new only -------------------------------------------------------------
$shared = Get-SharedNumber $all
$new = @($all | Where-Object { -not (Test-SeenPosting $_ $seen $shared) })
Write-Log "$($all.Count) postings retrieved, $($new.Count) not seen before." 'OK'
if ($new.Count -eq 0) {
    Write-Log 'Nothing new since the last run.' 'OK'
    # Postings known by their old keys are carried over to the new ones on a quiet day too.
    if (-not $DryRun -and (Add-SeenPosting $all $seen $shared $logStamp.Substring(0, 15)) -gt 0) { Save-SeenState $seen $stateFile }
    Complete-Run; exit $script:ExitCode
}

# --- title and location screen (cheap, runs before detail fetches) --------
$appliedHits = 0
$repeats = Add-RepeatScreen $all $new
if ($repeats -gt 0) { Write-Log "$repeats new postings are copies of another one (same number, title and place); screened out." }
foreach ($p in $new) {
    if ($p.Screen -eq 'out') { continue }
    if (Test-AppliedPosting $p $applied) { $p.Screen = 'out'; $p.Reason = 'already applied'; $appliedHits++; continue }
    $t = Test-TitleMatch $p.Title
    if (-not $t.Ok) { $p.Screen = 'out'; $p.Reason = $t.Reason; continue }
    $l = Test-LocationMatch $p.Location $p.Title
    if (-not $l.Ok) { $p.Screen = 'out'; $p.Reason = $l.Reason; continue }
    $p.Screen = 'keep'; $p.Reason = $t.Reason
    # Appended here and nowhere else: the re-screen pass below calls
    # Test-LocationMatch again and would duplicate the note.
    if ($l.Check) { $p.Reason = ($p.Reason + ' | ' + $l.Check).Trim(' |') }
}

if ($appliedHits -gt 0) { Write-Log "$appliedHits new postings are on the applied list; screened out as already applied." }

# --- detail fetch only for survivors -------------------------------------
$keepers = @($new | Where-Object { $_.Screen -eq 'keep' })
if (-not $SkipDetail) {
    # Dayforce postings arrive with their text, so they need the detail call only
    # when that text gave no pay.
    $needDetail = @($keepers | Where-Object { $_.PSObject.Properties.Name -contains 'DetailPath' -and
        (-not $_.Content -or ($_.Source -eq 'Dayforce' -and -not $_.Pay) -or ($_.Source -eq 'SuccessFactors' -and -not $_.Posted)) })
    if ($needDetail.Count -gt 0) {
        Write-Log "Fetching detail for $($needDetail.Count) postings..." 'STEP'
        $i = 0
        foreach ($p in $needDetail) {
            $i++
            Write-Log "   [$i/$($needDetail.Count)] $($p.Company) - $($p.Title)"
            switch ($p.Source) {
                'Workday'   { Add-WorkdayDetail   $p }
                'Microsoft' { Add-MicrosoftDetail $p }
                'ADP'       { Add-AdpDetail       $p }
                'iCIMS'     { Add-IcimsDetail     $p }
                'UltiPro'   { Add-UltiProDetail   $p }
                'Dayforce'  { Add-DayforceDetail  $p }
                'Rippling'  { Add-RipplingDetail  $p }
                'Paylocity' { Add-PaylocityDetail $p }
                'ApplicantPro' { Add-ApplicantProDetail $p }
                'SmartRecruiters' { Add-SmartRecruitersDetail $p }
                'Jobvite'   { Add-JobviteDetail   $p }
                'SuccessFactors' { Add-SuccessFactorsDetail $p }
                'Oracle'    { Add-OracleDetail    $p }
                'Eightfold' { Add-EightfoldDetail $p }
                'Taleo'     { Add-TaleoDetail     $p }
                { $_ -in 'Greenhouse', 'Lever', 'Ashby' } { Add-BoardPageDetail $p }
            }
        }
    }
    # re-screen now that detail text is in hand
    foreach ($p in $keepers) {
        if ($p.Screen -eq 'out') { continue }
        $l = Test-LocationMatch $p.Location $p.Title
        if (-not $l.Ok) { $p.Screen = 'out'; $p.Reason = $l.Reason; continue }
        if ($p.NeedsLicence) { $p.Screen = 'out'; $p.Reason = "requires a driver's licence"; continue }
        # Physical-demand gate, added 2026-09-24. Computed here rather than on the posting
        # object because Content is only guaranteed populated after detail fetch.
        $phys    = @(Test-PhysicalDemand $p.Content)
        $physOut = @($phys | Where-Object { $_.Level -eq 'out' })
        if ($physOut.Count -gt 0) {
            $p.Screen = 'out'
            $p.Reason = 'physical requirement: ' + (($physOut | ForEach-Object { $_.Why }) -join '; ')
            continue
        }
        # Pay floor and travel limit, added 2026-12-15 (1.18.0). Both are off until
        # PayFloor / TravelMax are set, and a posting that states neither is kept.
        $payMiss = Test-PayFloor $p.Pay
        if ($payMiss) { $p.Screen = 'out'; $p.Reason = $payMiss; continue }
        $travelMiss = Test-TravelLimit $p.Content
        if ($travelMiss) { $p.Screen = 'out'; $p.Reason = $travelMiss; continue }
        $physChk = @($phys | Where-Object { $_.Level -eq 'check' })
        if ($physChk.Count -gt 0) {
            $p.Reason = ($p.Reason + ' | CHECK physical: ' + (($physChk | ForEach-Object { $_.Why }) -join '; ')).Trim(' |')
        }
        # Clearance gate, added 2026-11-03. ClearanceScreen in the profile decides
        # whether a required clearance drops the posting or only flags it.
        $clr = @(Test-ClearanceRequired $p.Content)
        $clrOut = @($clr | Where-Object { $_.Level -eq 'out' })
        if ($clrOut.Count -gt 0) {
            $p.Screen = 'out'
            $p.Reason = 'clearance: ' + (($clrOut | ForEach-Object { $_.Why }) -join '; ')
            continue
        }
        foreach ($c in $clr) { $p.Reason = ($p.Reason + ' | CHECK clearance: ' + $c.Why).Trim(' |') }
        # Degree gate. From 2026-09-09 a hard degree only flagged the lead: Get-DegreeFlag
        # reads prose and can be wrong, and the one it killed that day -- a
        # contracts-and-licensing req, in-region and in the target title family -- was
        # a lead that should not have vanished. Since 1.15.0 DegreeScreen lets the
        # profile choose; 'check' keeps that behaviour, and a dropped posting is still
        # in screened.csv with its reason for anyone who wants to look.
        $deg = Get-DegreeScreen $p.Degree
        if ($deg -eq 'out') {
            $p.Screen = 'out'
            $p.Reason = 'degree stated with no equivalency clause'
            continue
        }
        if ($deg -eq 'check') { $p.Reason = ($p.Reason + ' | CHECK: degree stated with no equivalency clause').Trim(' |') }

        # Developer-in-disguise, added 2026-09-10 after a university's "Senior Systems
        # Engineer" req turned out to be a developer post -- the second in a
        # fortnight after a startup's "Junior Systems Administrator".
        $dev = @(Test-DeveloperRole $p.Content)
        if ($dev.Count -gt 0) {
            $p.Reason = ($p.Reason + ' | CHECK: reads like a software engineering role (' + ($dev -join '; ') + ')').Trim(' |')
        }

        # Property asset-manager gate, added 2026-11-23 (1.15.1). TitleProtect keeps
        # every asset-manager title alive past \bmanager\b; this drops the ones the
        # title or text shows are about buildings, not IT assets.
        $prop = @(Test-PropertyAssetManager $p.Title $p.Content)
        if ($prop.Count -gt 0) {
            $p.Screen = 'out'
            $p.Reason = 'asset manager for property, not IT: ' + ($prop -join ', ')
            continue
        }

        # Brand-licensing gate, added 2026-11-30 (1.16.2). TitleProtect keeps every
        # licensing-manager title alive past \bmanager\b; this drops the ones the
        # title or text shows are about brands and consumer products, not software.
        $brand = @(Test-BrandLicensing $p.Title $p.Content)
        if ($brand.Count -gt 0) {
            $p.Screen = 'out'
            $p.Reason = 'licensing for brands or products, not software: ' + ($brand -join ', ')
            continue
        }
        # Provider-licensing gate, added 2026-12-15 (1.17.6): the bare 'licensing'
        # include also matches licensing clinicians and care providers.
        $care = @(Test-ProviderLicensing $p.Title $p.Content)
        if ($care.Count -gt 0) {
            $p.Screen = 'out'
            $p.Reason = 'licensing for clinicians or care providers, not software: ' + ($care -join ', ')
            continue
        }

        # Compliance-title IT-context gate, added 2026-09-30. 'compliance analyst'
        # and its siblings measured 2-for-2 noise. The title alone no longer carries
        # a posting: when it is the ONLY match, the body has to show IT context.
        if (Test-ComplianceTitleOnly $p.Title) {
            $itc = @(Test-ItContext $p.Content)
            if ([string]::IsNullOrWhiteSpace($p.Content)) {
                # No detail fetched -- flag, never drop. An empty body is a fetch
                # failure, not evidence the req is out of scope. Same reasoning that
                # stopped Get-DegreeFlag killing the licensing req on 2026-09-09.
                $p.Reason = ($p.Reason + ' | CHECK: compliance title, no description retrieved').Trim(' |')
            }
            elseif ($itc.Count -eq 0) {
                $p.Screen = 'out'
                $p.Reason = 'compliance title with no IT context in the description'
                continue
            }
            else {
                $p.Reason = ($p.Reason + ' | IT context: ' + (($itc | Select-Object -First 4) -join '; ')).Trim(' |')
            }
        }

        # Remote vetting, added 2026-09-10 when national remote came back in scope.
        # Runs on postings whose LOCATION or TITLE reads remote (title added
        # 2026-09-21) -- an onsite in-region req that happens to mention Eastern time
        # is not a remote-hours problem, but a req titled "- Remote" and filed
        # against a head office is, and needs the same residency screen.
        if ((Test-IsRemote $p.Location) -or (Test-IsRemoteTitle $p.Title)) {
            $p.Remote = $true
            $rf = Test-RemoteFlags $p.Content
            if ($rf.Block) { $p.Screen = 'out'; $p.Reason = $rf.Block; continue }
            foreach ($f in $rf.Flags) { $p.Reason = ($p.Reason + ' | ' + $f).Trim(' |') }
            if (-not $p.Pay) { $p.Reason = ($p.Reason + ' | CHECK: remote with no published range -- ask before investing time').Trim(' |') }
        }
    }
}

$candidates = @($new | Where-Object { $_.Screen -eq 'keep' })
$screened   = @($new | Where-Object { $_.Screen -eq 'out'  })

# --- write outputs --------------------------------------------------------
# Filenames carry the TIME as well as the date. On 2026-09-09 two runs an hour apart
# both wrote sweep-2026-09-09-candidates.json and the second destroyed the first --
# and because the first had already updated _seen.json, its candidates were gone for good.
$stamp   = Get-Date -Format 'yyyy-MM-dd-HHmm'
$candCsv = Join-Path $sweepDir "sweep-$stamp-candidates.csv"
$candJson= Join-Path $sweepDir "sweep-$stamp-candidates.json"
$outCsv  = Join-Path $sweepDir "sweep-$stamp-screened.csv"

$summaryCols = 'Company','Title','Location','Remote','Pay','Degree','NeedsLicence','Posted','ReqId','Source','Url'
# Windows PowerShell 5.1 writes a #TYPE line unless told not to. PowerShell 6+ never
# does, and 7.7 warns on every run that -NoTypeInformation is obsolete.
$csvArgs = @{ Encoding = 'UTF8' }
if ($PSVersionTable.PSVersion.Major -lt 6) { $csvArgs['NoTypeInformation'] = $true }

if ($candidates.Count -gt 0) {
    $candidates | Select-Object $summaryCols | Export-Csv -Path $candCsv @csvArgs
    $candidates | Select-Object ($summaryCols + 'Reason','Content') | ConvertTo-Json -Depth 4 |
        Out-File -FilePath $candJson -Encoding UTF8
}
if ($screened.Count -gt 0) {
    $screened | Select-Object ($summaryCols + 'Reason') | Export-Csv -Path $outCsv @csvArgs
}

Write-Host ''
Write-Log "CANDIDATES: $($candidates.Count)" 'OK'
$candidates | Select-Object Company,Title,Location,Remote,Pay,Degree | Format-Table -AutoSize
Write-Log "SCREENED OUT: $($screened.Count)  (see $([IO.Path]::GetFileName($outCsv)))"

if ($candidates.Count -gt 0) {
    Write-Log "Wrote $candCsv"
    Write-Log "Wrote $candJson  <- hand this one to Claude" 'OK'
}

# --- update state ---------------------------------------------------------
if ($DryRun) {
    Write-Log 'DryRun: state file NOT updated.'
} else {
    $null = Add-SeenPosting $all $seen $shared $stamp
    Save-SeenState $seen $stateFile
}

Complete-Run
exit $script:ExitCode
