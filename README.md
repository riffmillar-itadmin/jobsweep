# JobSweep

A PowerShell job-board sweep. It polls applicant-tracking-system APIs across a
list of employers, screens the results against your own title and geography
rules, and writes a candidate list — so the reading you do each morning is a
dozen postings worth judging rather than four hundred worth skimming.

It is a screening tool, not a matching tool. **Every rule is designed to hand a
borderline posting to a human rather than bin it**, because the failure that
costs you a job is the one that looks like a quiet week.

## Why the filters are shaped the way they are

Every silent-screening bug this project has had looked identical from the
outside: *nothing was posted this week.* None of them threw an error.

- `\bmanager\b` in the exclude list killed **Software Asset Manager** — a
  target title — so `TitleProtect` now wins outright over `TitleExclude`.
- A bare `entra` matched **CENTRAl Kitchen**; a bare `iam` matches **Williams**.
  Stems that are also substrings are anchored with `\b`.
- A bare `licens` matched five clinical reqs — *Licensed Child, Youth & Family
  Therapist* — so it is anchored to the software sense.
- A bare state name in the include list passes that state's namesakes elsewhere
  (`washington` lets **Washington, DC** through), which is why a namesake is a
  *commute* exclusion rather than a country one.
- A malformed location field, the literal string `US-`, fell past every check
  to "location out of scope" and dropped the best lead of that week.

**A green exit code says the plumbing worked, not that the filter is right.**
That is what the test suite is for.

## Layout

| File | Ships | What it is |
|---|---|---|
| `Invoke-JobSweep.ps1` | ✅ | The collector. Providers, paging, retry, screening, output. |
| `JobSweep.targeting.psd1` | ✅ | **What counts as a job worth looking at.** Title rules only — this describes a search, not a person. |
| `JobSweep.local.psd1` | ⛔ **gitignored** | **Where you will go and who you are watching.** Geography, commute boundary, remote rules, and the employer list. |
| `JobSweep.targeting.example.psd1` | ✅ | A simpler starting point if you are retargeting the sweep. |
| `JobSweep.local.example.psd1` | ✅ | A worked geography for a fictional state (Westmark) with placeholder employers. Copy it and replace every name. |
| `Find-JobSweepSources.ps1` | ✅ | The source scout. Turns careers URLs, company names or an employer list into `Sources` entries you can paste, finding careers pages on the way. See [Finding new sources](#finding-new-sources). |
| `Find-JobSweepEmployers.ps1` | ✅ | Employer discovery. Lists employers in your zone from public datasets, for the scout to work through. See [Finding employers](#finding-employers). |
| `Initialize-JobSweep.ps1` | ✅ | First-time setup. Creates your profile from the example and never changes a file that is already there. |
| `Test-JobSweepFilters.ps1` | ✅ | The regression suite. 1476 cases, no network. |
| `Test-JobSweepModule.ps1` | ✅ | Builds the Gallery module, then installs and runs it against a fake employer. No network. |
| `Test-JobSweepLint.ps1` | ✅ | Lints every script with PSScriptAnalyzer, exactly as CI does. Fails on errors and warnings. |
| `JobSweep.Summary.ps1` | ✅ | The summary banner the tests, lint and scout end with. See [Tests](#tests). |
| `PSScriptAnalyzerSettings.psd1` | ✅ | Lint rules for PSScriptAnalyzer: which rules are off and why. Read by the command line and the VS Code PowerShell extension. |
| `CLAUDE.md` | ✅ | Rules for Claude Code sessions in this repo. Personal ones go in a gitignored `CLAUDE.local.md`. |
| `prompts/build-tracking-board.md` | ✅ | A Claude prompt that turns your sweeps and your criteria into a job tracking board. |
| `docs/example-board.html` | ✅ | An example tracking board for a fictional job seeker in Westmark. Open it in a browser. Every name and figure is invented. |
| `tools/Build-Module.ps1` | ✅ | Builds the module for the PowerShell Gallery. See [The Gallery module](#the-gallery-module). |
| `docs/images/` | ✅ | Screenshots of the example board, used in this README. |

`JobSweep.local.psd1` is the file that must never be published. It is first in
`.gitignore` for that reason. Before making a repository public, read
`git status` and the full diff and confirm it is **absent from the commit**,
not merely present-and-ignored.

## Getting started

JobSweep runs on Windows PowerShell 5.1 and PowerShell 7, needs no administrator
rights, and stores no sign-in or password.

### From the PowerShell Gallery

```powershell
Install-Module JobSweep -Scope CurrentUser

# 1. Create your profile in Documents\JobSweep.
Initialize-JobSweep

# 2. Fill it in: see "What to fill in" below.
notepad "$([Environment]::GetFolderPath('MyDocuments'))\JobSweep\JobSweep.local.psd1"

# 3. Try one provider without saving anything, then run the full sweep.
Invoke-JobSweep -Source Greenhouse -DryRun
Invoke-JobSweep
```

| Command | In a clone |
|---|---|
| `Initialize-JobSweep` | `Initialize-JobSweep.ps1` |
| `Invoke-JobSweep` | `Invoke-JobSweep.ps1` |
| `Find-JobSweepSource` | `Find-JobSweepSources.ps1` |
| `Find-JobSweepEmployer` | `Find-JobSweepEmployers.ps1` |

The commands take the same parameters as the scripts, and `Get-Help` works on
each. The rest of this page names the scripts; use whichever you installed.

Your profile and your sweeps live in `Documents\JobSweep`, never in the module's
own folder, so `Update-Module JobSweep` doesn't touch them. To use another
folder, set the `JOBSWEEP_HOME` environment variable to its full path.

If Windows PowerShell says that running scripts is disabled, use PowerShell 7
or allow scripts for your own account with
`Set-ExecutionPolicy RemoteSigned -Scope CurrentUser`.

To run it from Task Scheduler with the [exit code](#exit-codes) reported, start
`pwsh` (or `powershell.exe`) with these arguments:

```text
-NoProfile -Command "Invoke-JobSweep; exit $LASTEXITCODE"
```

### From GitHub

```powershell
git clone https://github.com/riffmillar-itadmin/jobsweep.git
cd jobsweep

# 1. The suite runs green immediately, against the shipped example geography.
.\Test-JobSweepFilters.ps1

# 2. Create your profile beside the scripts, then fill it in.
.\Initialize-JobSweep.ps1

# 3. Point the suite at your profile to see what your own rules do. Checks that
#    name the example's fictional towns are skipped and counted; assert your own
#    places in a Test-JobSweepProfile.ps1 beside your profile (also gitignored).
.\Test-JobSweepFilters.ps1 -ProfilePath @('.\JobSweep.targeting.psd1', '.\JobSweep.local.psd1')

# 4. Sweep.
.\Invoke-JobSweep.ps1
```

### What to fill in

`JobSweep.local.psd1` starts as a copy of the example, so replace every place and
employer in it:

- `LocationInclude` and `CommuteExclude`: where you will and won't work.
- `Sources`: the employers to read, with their real board names.
- `ClearanceScreen`: will you take a job that needs a clearance you don't hold?
- `DegreeScreen`: will you apply where a degree is required with no equivalency
  clause?
- `PayFloor` and `TravelMax`: your pay and travel limits.
- `OutputRoot`, if your sweeps should go to another folder.

The title rules that ship look for IT operations, endpoint and identity jobs. For
another kind of job, `Initialize-JobSweep -IncludeTitleRules` puts a copy beside
your profile to edit. Without one, JobSweep uses the shipped rules and you get
improvements to them with each update.

### Where files are read and written

The collector defaults to the title rules and your local profile and **stops if
either is missing**, by design — a profile that fails to load leaves the title
list empty, matches nothing, and reports a normal-looking quiet day.

Output goes to `<OutputRoot>\Sweeps`. `OutputRoot` is, in order of precedence,
the `-OutputRoot` parameter, the `OutputRoot` key in your local profile
(`%USERPROFILE%`-style variables are expanded), or the folder your profile is
in: `Documents\JobSweep` for the module, or the clone, where `Sweeps\` is
gitignored. Whichever applies must already exist: the
run stops rather than create a folder somewhere nobody looks.

### Exit codes

| Code | Meaning |
|---|---|
| 0 | Clean run. |
| 1 | Finished, with a warning or an employer that couldn't be read. The log says which. |
| 2 | Stopped before finishing. The log says why. |

## How screening works

**Titles**, in this precedence and the order matters:

1. `TitleProtect` — wins outright. Use it for titles your exclusions would
   otherwise eat.
2. `TitleExclude` — excludes the posting.
3. `TitleInclude` — a posting must match one of these to survive.

**Locations**: a posting reading as remote is screened against `LocationExclude`
and the `RemoteBlock` patterns, which catch the *"we cannot hire in your state"*
clause buried in an otherwise-remote listing. An onsite posting must match
`LocationInclude` and must not match `CommuteExclude`.

Two escape hatches handle geography a city rule cannot settle, and both **flag**
with `CHECK:` rather than deciding. `WorksiteCheck` covers a city that is only
partly in scope: a posting carries a city and never a street address, so when
half a city is reachable and half is not, the question travels with the posting
instead of the posting disappearing. `RegionCheck` covers a string that names no
city at all — *"Greater Metro Area"*, *"Bay Region"*. Left alone those either
match `LocationInclude` on a substring and pass unflagged, or match nothing and
are dropped; either way the screening is silently wrong, so they are flagged in
both directions.

**Clearances**: `ClearanceScreen` in your local profile answers one question:
will you take a job that needs an active Secret, Top Secret or TS/SCI clearance
you don't already hold? `'drop'` screens out postings that require one, `'check'`
(the default) keeps them with a `CHECK` note, and `'off'` turns the screen off.
A posting that offers a path to a clearance, such as *"ability to obtain"* or
*"must obtain within 90 days"*, or only prefers one, is always kept with a
`CHECK` note. "Secret" counts only beside the word clearance, so *"trade
secrets"* is not a hit.

**Degrees**: `DegreeScreen` works the same way for a bachelor's degree stated
with no equivalency clause (no *"or equivalent experience"*, *"in lieu of"*).
`'drop'` screens those postings out, `'check'` (the default) keeps them with a
`CHECK` note, and `'off'` leaves no note. A posting that accepts equivalent
experience is never dropped. The degree is read from prose and can be misread,
so a dropped posting stays in `screened.csv` with its reason.

**Pay and travel**: `PayFloor` is a yearly figure. A posting whose stated pay
tops out below it is screened out; hourly pay counts at 2,080 hours, weekly at
52 and monthly at 12, and a range with no unit is read as hourly under $300 and
yearly from $20,000, with anything between left alone. Only the top of the
range counts, so a wide band that reaches your floor is kept. `TravelMax` is a
percentage: a posting that states more travel than that ("up to 75% travel",
"10-20% travel" counts as 20) is screened out, and one at or under it keeps its
`CHECK` note. Both are `0` (off) until you set them, and a posting that states
no pay or no travel figure is always kept.

**Applied postings**: the seen-state (`Sweeps\_seen.json`) only knows what the
sweep itself has reported. A posting you applied to from somewhere else, or one
that comes back under a new link, would be reported as new. List those in
`Sweeps\_applied.txt`, one per line, and they are screened out as
`already applied`:

```text
# Source|ReqId, from the Source and ReqId columns of a candidates file
iCIMS|1234
# or the posting's URL; tracking parameters after ? are ignored
https://jobs.example.org/careers/9012-systems-engineer
```

Employers on the same provider can use the same number (two can each have an
`ADP|X-1001`). A `Source|ReqId` line matches both, so use the URL when that matters.

The file is optional and is ignored by git. A line that is neither a URL nor a
`Source|ReqId` key is reported as a warning in the log, not silently skipped.

## Tracking board (optional)

The sweep finds and screens postings; deciding which ones are worth an
application is a judgement call. [`prompts/build-tracking-board.md`](prompts/build-tracking-board.md)
is a prompt for Claude that makes that call against **your** criteria and turns
the result into a board you track applications on.

`Initialize-JobSweep` puts a copy for you to fill in beside your profile, named
`build-tracking-board.local.md`. Your criteria are personal, and in a clone
`*.local.md` is gitignored.

1. In the copy, fill in **Part 1**: must-haves, nice-to-haves, deal-breakers,
   minimum pay, and how hours convert to a yearly figure.
2. Give the copy and your sweep results to Claude:
   - **Claude Code**: run it from the folder that holds `Sweeps\`, or say where
     that folder is.
   - **claude.ai or the Claude app**: attach the copy and the
     `sweep-*-candidates.json` files you want on the board.
3. Claude asks where the board should live: a **local HTML file** you open from
   disk, or a private **claude.ai artifact** that saves itself.
4. After each sweep, run it again. New postings are added; nothing you've
   already moved or edited is changed.

Give it the `.json` files, not the `.csv`. Only the `.json` carries the full
posting text, which is what the scoring reads.

What you get: every posting scored 0–100 with the quoted reasons behind the
score; a progress track (New → Applied → Shortlisted → Interviewing → Offer)
and an Ended track (Passed / Rejected / Closed); pay converted to a yearly
figure for sorting; sorts, filters and notes; and card edits that stay locked
until you choose to change them.

![The example board: a coloured tile with a count for each stage, the search box and Filters button, and the first card](docs/images/example-board.png)

Click a stage tile to see only that stage. Each card shows the pay, arrangement,
degree requirement and commute, then its score with the reasons behind it, the
stage buttons, and your notes:

![One card opened: score 94, six of seven nice-to-haves met, a quote from the posting, the stage set to Interviewing, and a note](docs/images/example-board-card.png)

These screenshots are of [`docs/example-board.html`](docs/example-board.html),
a board for J. Seeker, a fictional job seeker in the fictional state of
Westmark. Every employer, posting, pay figure and note on it is invented.
Download it and open it in a browser to try the stages, filters and edits.
Changes you make are kept in that browser only.

A local board is saved as `job-board.html` beside your `Sweeps\` folder. It
holds your notes and stages, so it is gitignored in case that folder is this
one.

## Supported providers

Greenhouse, Lever, Workday, iCIMS, UltiPro, ADP (WorkforceNow and MyJobs), Dayforce, Rippling,
Paylocity, ApplicantPro (isolved Talent Acquisition), SmartRecruiters (public career-site pages), Ashby (public job-board API), Jobvite (public search pages), SAP SuccessFactors (career sites on the employer's own address), Oracle Cloud HCM (career sites, through their REST API), Eightfold (career sites, through their search API), Oracle Taleo (career sections), and the Microsoft careers API. `JobSweep.local.example.psd1` documents where to find the token,
tenant or board ID for each.

Greenhouse, Lever and Ashby have a fallback. If their job list doesn't answer, JobSweep
reads the employer's public job page instead and logs a warning.

## Finding new sources

A job site that aggregates postings has already filtered them, so an employer
whose own portal it never scraped stays invisible. `Find-JobSweepSources.ps1`
works from the other end. Give it careers URLs, company names, or both:

```powershell
.\Find-JobSweepSources.ps1 -Url 'https://examplehealth.wd1.myworkdayjobs.com/External' -Company 'Example Logistics, Inc.'
.\Find-JobSweepSources.ps1 -InputFile .\scout-list.txt     # one URL, name, or "Name, URL" per line
```

For each one it works out the provider and keys from the URL, or guesses the
slug from a name and probes Greenhouse, Lever, Dayforce and Rippling. It checks that the
board answers, counts its postings and the titles that pass your title screen,
skips what your profile already has, and prints `@{ Provider=... }` lines to
paste into `Sources`. It never writes to a profile. A name-based hit is a guess,
so open the board before you add it. Workday, iCIMS, UltiPro, ADP, Paylocity, ApplicantPro
and SmartRecruiters need a URL; for Paylocity it is the board URL with the GUID in it
(`recruiting.paylocity.com/recruiting/jobs/All/<GUID>`), since a posting URL
does not name its board. An ApplicantPro URL names its tenant in the host
(`<tenant>.applicantpro.com`). An ADP URL on `workforcenow.cloud.adp.com` gets
`AdpHost` in its line, because those employers are not found on the plain host.
An ADP MyJobs URL (`myjobs.adp.com/<name>/cx/...`) gives `MyJobs='<name>'`
instead of `Cid` and `CcId`; it is a different ADP product with its own reader.
A SmartRecruiters board or posting URL gives `Board='<name>'`, case kept: the
name is in the path (`careers.smartrecruiters.com/<Board>` or
`jobs.smartrecruiters.com/<Board>/<id>-<title>`) and is often not the company
name. An Ashby board or posting URL (`jobs.ashbyhq.com/<Board>/<id>`) gives
`Board='<name>'` too, and the scout checks that the board answers. So does a
Jobvite URL (`jobs.jobvite.com/<Board>/jobs` or `/<Board>/job/<id>`).
A SuccessFactors career site is on the employer's own address, so give the URL of
a posting (`https://jobs.<employer>.com/job/<title>/<number>/`) or of a search
page there; the scout turns it into `BaseUrl`. The careers-page finder knows such
a site by the files it loads.
For an Oracle Cloud HCM career site, give any URL that contains `/sites/<name>/`,
on `oraclecloud.com` or on the employer's own domain. The scout reads the site
number from the page, because the name in the address isn't always that number.
For an Eightfold career site, give any URL on `<co>.eightfold.ai/careers`, or a
posting (`/careers/job/<number>`) on the employer's own address. Add `Locations`
to the line it prints when the employer is a large one.
For an Oracle Taleo career section, give any URL that contains
`/careersection/<section>/`. A posting link without the section names no list.
Taleo Business Edition (`tbe.taleo.net`) is another product and isn't read.
The older Dayforce form, `usNN.dayforcehcm.com/CandidatePortal/<lang>/<namespace>`,
is read as the same board on `jobs.dayforcehcm.com`.

Starting from employer names instead, such as the list `Find-JobSweepEmployers.ps1`
writes, the scout first finds each careers page:

```powershell
.\Find-JobSweepSources.ps1 -EmployerCsv .\Sweeps\employers-2026-01-15.csv
```

For each employer it uses `careers_url` if the row has one, else the careers
link on the `website`, else a guessed website. A guess counts only when the
page title names the employer and the page names its `city`, so a namesake in
another state is refused. It then reads the applicant-tracking system behind the
careers page. A system the collector reads goes on to the usual probe and gets
a paste-ready line; any other is reported by name (`unsupported ATS (Paycom)`)
and counted in a tally. The rest are `no website found`, `no careers link
found`, `needs a browser`, `no ATS found` (the employer lists jobs on its own
site) or `blocked by robots`. Two employers that share a board get one paste
line. Every row goes to `finder-<date>.csv` beside the
list, and the summary holds the tally.

Employer pages are fetched only where the site's robots.txt allows it, a second
apart by default. Search engines do not allow automated searching, so the
finder never uses one: a row with no website relies on the guess, and a
website you add to the list by hand always wins.

Good places to find URLs:

- **Web search.** `site:myworkdayjobs.com "systems administrator" <your city>`,
  and the same with `boards.greenhouse.io`, `jobs.lever.co`, `icims.com`,
  `jobs.dayforcehcm.com` or `ats.rippling.com`, turns up portals an aggregator
  missed.
- **Job alert lists.** Take the company **names** only. Most job sites' terms
  forbid automated scraping, and a name is all the scout needs.

## Finding employers

The scout needs a name or a URL to start from. `Find-JobSweepEmployers.ps1`
supplies the names: it reads public, employer-level datasets for one state,
keeps the employers above a size floor whose address is in your zone, and
writes `Sweeps\employers-<date>.csv`, largest first.

```powershell
.\Find-JobSweepEmployers.ps1                      # every dataset in your profile
.\Find-JobSweepEmployers.ps1 -Dataset IRS -IncludeOutOfZone -OutFile .\zone-check.csv
```

| Dataset | What it is | Size |
|---|---|---|
| IRS | Exempt Organizations Business Master File, the state extract | revenue |
| NCUA | Credit union quarterly call report, the newest quarter | total assets |
| FDIC | BankFind API, active banks headquartered in the state | total assets |
| Local | Your own CSVs, for employers no dataset covers (public agencies, firms) | as you give it |

The state, the zone (ZIP prefixes, ZIPs and cities, with exclusions) and the
size floors live in the `Discovery` block of your local profile; the example
profile documents each key. Columns: `company, website, industry,
source_dataset, source_id, city, zip, size_measure, size_value, in_zone,
already_in_profile, notes`. A dataset whose columns change fails loudly with
the missing column named, and the others still run.

Some large names are not employers you can apply to: fundraising foundations,
grantmakers, pass-through funds, and units that hire through a parent's board.
`NameExclude` in the `Discovery` block takes regular expressions matched against
the employer name, in any case. Each match is dropped and printed as
`name excluded: <name> (<pattern>)`, and the summary counts them. Anchor a
pattern (`^...$`) to drop one name rather than a family of names.
`IndustryExclude` works the same way on the `industry` column, for kinds of
employer you never want (consultancies, for example), whichever dataset or CSV
names them; matches print as `industry excluded:`. A `source_dataset` column in
your own CSV is kept when it is set (for example `manual`), so hand-kept rows
stay distinguishable in the merged list. An `in_zone` column (`true` or
`false`) in your own CSV wins over the ZIP and city test, for rows you have
already checked against your zone or that have no address.

It checks each site's robots.txt before every request and does not fetch a
path that is disallowed; requests are a second apart and carry a descriptive
User-Agent. It never writes to a profile. Datasets give a mailing address, so a
large organisation can show the city of its head office rather than where you
would work, and most rows have no website yet: treat the list as names to look
up, not as sources.

## Profiles

Profiles are **replace-by-key, not deep-merged**: a key present in a profile
replaces the built-in default wholesale, so a list can be shortened as well as
extended. Files apply in order, so a later one wins. They are read with
`Import-PowerShellDataFile`, which parses data and will not execute code — which
is the point.

The merge fails loudly if `TitleInclude`, `TitleExclude`, `LocationInclude` or
`Sources` ends up missing or empty.

## Tests

```powershell
.\Test-JobSweepFilters.ps1                # the edition you are in
.\Test-JobSweepFilters.ps1 -BothEditions  # Windows PowerShell 5.1 AND PowerShell 7
```

No network, no state, no output files. It pulls the config block and the pure
`Test-*` / `Get-*` functions out of `Invoke-JobSweep.ps1` with the PowerShell
AST, so it tests the real filter rather than a copy that can drift. Run it
after any change to the title, location or remote lists.

The collector supports both editions, and a pass on one says nothing about the
other. `-BothEditions` runs the suite in a separate `powershell.exe` and `pwsh`
process with the same `-SweepScript` / `-ProfilePath`, prints a summary, and
exits 1 if either edition fails **or is not installed**. Use it before every
commit.

Every test run, lint run and scout run ends the same way, so the result is easy
to find and copy: two blank lines, a full-width `#` banner with the script,
status and counts, then the target, run time and PowerShell version, one table
with everything the result needs, and a matching RESULT bar. The bars are
green when everything passed, dark yellow when something was skipped, and red
when anything failed. A check that throws is counted as a failure, and the
summary still prints.

```text
########################################################################
##  Test-JobSweepFilters.ps1 -BothEditions  |  PASS  |  Pass 2914  Fail 0  Skip 0
########################################################################
Target:  .\Invoke-JobSweep.ps1
Run:     2026-11-19 09:15
PS:      Core 7.4.6

Edition        Version        Profile                                               Pass Fail Skipped Result
-------        -------        -------                                               ---- ---- ------- ------
powershell.exe 5.1.26100.1234 JobSweep.targeting.psd1 + JobSweep.local.example.psd1 1476    0       0 PASS
pwsh           7.4.6          JobSweep.targeting.psd1 + JobSweep.local.example.psd1 1476    0       0 PASS

########################################################################
##  RESULT: PASS  (Pass 2914  Fail 0  Skip 0)
########################################################################
```

The module has its own test, which needs no network either. It never touches your
own profile or sweeps:

```powershell
.\Test-JobSweepModule.ps1 -BothEditions
```

GitHub Actions runs both `-BothEditions` checks on every push to `main`
and every pull request ([`.github/workflows/tests.yml`](.github/workflows/tests.yml)),
on a Windows runner that has both editions. It can also be started by hand
from the repository's **Actions** tab.

The scripts also lint clean under [PSScriptAnalyzer](https://github.com/PowerShell/PSScriptAnalyzer):

```powershell
.\Test-JobSweepLint.ps1                            # PowerShell 7
powershell.exe -File .\Test-JobSweepLint.ps1       # Windows PowerShell 5.1
.\Test-JobSweepLint.ps1 -BothEditions              # both, one summary table
```

It uses `PSScriptAnalyzerSettings.psd1`, installs the pinned analyzer version
for your user if it is missing, and exits 1 on any error or warning;
Information findings are listed but don't fail. The settings file explains
each rule that is switched off; the few deliberate exceptions are marked on the
function itself. CI runs the same script on both editions in a separate job,
alongside the tests, and shows each finding as an annotation on its line.

### The Gallery module

`tools/Build-Module.ps1` builds the module in `out\JobSweep` from the scripts in
this repository. Only the files it lists go in, so a private profile beside the
scripts can't be published by accident. Its version and release notes come from
`$JobSweepVersion` and the changelog below. To publish, give
`Publish-PSResource` the manifest, not the folder:

```powershell
.\tools\Build-Module.ps1
Publish-PSResource -Path .\out\JobSweep\JobSweep.psd1 -Repository PSGallery -ApiKey $key
```

## Requirements

Windows PowerShell 5.1 or PowerShell 7. Nothing else to install.

## How this is built

I build JobSweep with Claude Code as a pair programmer, under the rules in
[`CLAUDE.md`](CLAUDE.md), and I review every change before it is committed. The
filter regression suite runs on Windows PowerShell 5.1 and PowerShell 7, and CI
runs it and PSScriptAnalyzer lint on every pull request and every push to
`main`. Every release is a signed tag. The AI writes drafts; the tests and I
decide what ships.

## Changelog

- **2.0.1** (2026-12-27): a job system that is down no longer holds up the sweep.
  - During an iCIMS outage, each of 19 employers was retried in full, which took 13.5
    minutes. After two sites on a job system can't be found, its other sites are now
    tried once each, and the log says so.
  - The first site that answers puts the retries back. Server errors, and timeouts on
    any other job system, are retried as before.
  - 19 new regression cases (1476).
- **2.0.0** (2026-12-27): JobSweep is a module on the PowerShell Gallery.
  - `Install-Module JobSweep -Scope CurrentUser` adds four commands: `Initialize-JobSweep`,
    `Invoke-JobSweep`, `Find-JobSweepSource` and `Find-JobSweepEmployer`. They run the
    same scripts with the same settings.
  - The module keeps your profile and your sweeps in `Documents\JobSweep`, so an update
    never touches them.
  - `Initialize-JobSweep` creates your first profile from the example.
  - A clone or a download works as before, with your files beside the scripts.
  - The example tracking board, its screenshots and the prompt that builds yours have a
    new design: stage tiles that filter, one Filters button, and clearer cards.
  - `LocationExclude`, `CommuteExclude`, `RemoteBlock` and `TitleProtect` can be left out
    of a profile. Leaving one out used to stop the sweep after it had read every board.
  - 1 new regression case (1457), and a separate module test on both editions.
- **1.24.2** (2026-12-27): Greenhouse postings have the right date and clean text.
  - The posted date was the last edit, so a posting from months ago could look days old.
    It is now the date the posting was first published.
  - The posting text still had HTML tags in it, which could hide a phrase from the
    screens. It is now plain text.
  - 4 new regression cases (1456).
- **1.24.1** (2026-12-27): pay with "USD" after the figure is found.
  - "$71,500 USD to $93,500 USD" was reported as blank, so the pay floor didn't apply to
    those postings.
  - 5 new regression cases (1452).
- **1.24.0** (2026-12-27): a second way to read Greenhouse, Lever and Ashby.
  - When one of these job lists stops answering, the employer's public job page is read
    instead, and the log says so with a warning. Those employers used to be skipped for
    that run.
  - The page carries the same posting ids, so nothing you have already seen comes back
    as new. Posting text and pay are then fetched only for postings that pass your title
    and location rules.
  - Greenhouse employers that send visitors to their own careers site can't be read this
    way. They still fail with the original error.
  - A Greenhouse or Lever reply that isn't a job list is now an error. It used to look
    like an employer with no openings.
  - 26 new regression cases (1447).
- **1.23.7** (2026-12-27): Lever postings are read in full.
  - A posting open in several places showed only the first one, so your location rules
    could drop a job you wanted. Every place is now read, and a posting marked remote
    says so.
  - The employer's own pay range and the closing text are read too. Pay stated only
    there was reported as blank.
  - 10 new regression cases (1421).
- **1.23.6** (2026-12-26): Jobvite boards with a second page layout are read.
  - On some boards the whole row is one link around the title and the place. No row
    was recognised there, so the employer failed with "none could be read".
  - The source scout reads both layouts too.
  - 3 new regression cases (1411).
- **1.23.5** (2026-12-26): accented letters and dashes come through on Windows
  PowerShell 5.1 for every provider.
  - Greenhouse, Rippling, ADP MyJobs and others don't say which character set their
    replies use. Windows PowerShell 5.1 then read them as Latin-1, so an accented letter
    in a title or place arrived as two wrong ones. Replies are now read as UTF-8.
  - PowerShell 7 was never affected.
  - 6 new regression cases (1408).
- **1.23.4** (2026-12-26): ADP MyJobs employers are read in full.
  - One posting with a city and no state stopped the whole employer, so none of its
    postings were read. The run logged it as a failed source.
  - Reading stopped at 600 postings. It now asks for 100 at a time, up to 10,000.
  - A posting outside the United States names its country, so your location rules see it.
  - A posting with several places is kept for you to judge, as for other providers.
    One place too far away used to screen out the whole posting.
  - 6 new regression cases (1402).
- **1.23.3** (2026-12-26): Dayforce postings that share a requisition number no longer
  hide each other.
  - Some employers list many postings under one requisition number. The sweep remembered
    the number, so once one posting was seen the others never showed. It now remembers
    each posting's own id.
  - `_seen.json` is carried over by itself, dates included. Where several current
    postings share a number, nothing says which one was seen, so they are shown once more.
  - Some employers repost a job every week and leave every copy listed. Copies with the
    same number, title and place are reported once, the newest one. The rest are in the
    screened file with that reason.
  - A job reposted after the earlier copy was taken down is reported as new. If you
    applied to it, `_applied.txt` still screens it out by number.
  - Pay is found on an employer's second and later job boards, which answered 404.
  - 24 new regression cases (1396).
- **1.23.2** (2026-12-26): every page of a SmartRecruiters board is read.
  - Some boards are one long list with no department groups. The reader stopped at the
    first page there, 49 postings on a board of nearly 300, and logged no warning.
  - On boards grouped by place, the postings behind a group's "more" link were missed.
  - The source scout says when it counted only the first page of such a board.
  - 9 new regression cases (1372).
- **1.23.1** (2026-12-26): a new posting is no longer hidden because another employer
  used the same number.
  - The sweep remembered a posting by provider and number. On Workday, ADP, iCIMS,
    UltiPro, Dayforce and SuccessFactors each employer numbers its own postings, so a
    second employer's X-1001 counted as already seen. The employer is now part of the key.
  - `_seen.json` is carried over by itself. An old entry still counts until its
    employer has been read once, and keeps its date.
  - If two employers share an old entry on that first run, nothing says whose it was,
    so both postings are reported once more.
  - The candidates and screened files, and `_applied.txt`, keep their format.
  - 26 new regression cases (1363), five of them runs of the whole collector.
- **1.23.0** (2026-12-25): an Oracle Taleo provider.
  - Taleo career sections are read, with the date, place, full text and the pay from
    the employer's own fields. Profile key: `BaseUrl`,
    `https://<co>.taleo.net/careersection/<section>`.
  - Newer sections list their postings as JSON. Older ones keep them in the page and
    send the rest, 100 at a time, when its form is sent back. The collector finds out which it has.
  - `Queries` is optional and works on newer sections only. The newest 3,000 postings
    are read, with a warning if there are more.
  - A place given as "Multiple Locations" is left blank, so the location screen keeps
    the posting, and its own page then names every place.
  - A list can count more postings than it serves. The site map then shows which ones
    are missing, and up to 200 are read from their own pages.
  - Failover: when the list is down, the section's site map gives the job numbers and
    up to 200 postings are read from their own pages.
  - The scout and the careers-page finder recognise a career section. Taleo Business
    Edition is another product, and the finder reports it as not read.
  - 77 new regression cases (1337).
- **1.22.1** (2026-12-25): three pay wordings are read that used to leave Pay blank,
  for every provider.
  - "between $72,000 and $138,000 per year", and a range in plain numbers with the
    currency beside it, such as "98,000 - 121,000 USD".
  - "The pay scale is $38.40 - $55.90", an hourly range that names no unit.
  - The first two count only after a pay word in the same sentence, so budgets, revenue and
    copays still aren't read as pay.
  - `PayFloor` can now screen these postings. A blank Pay always passes it.
  - Every pay range in the test samples is now an invented one.
  - 14 new regression cases (1260).
- **1.22.0** (2026-12-25): an Eightfold provider.
  - Eightfold career sites are read from their search API, with the date and every
    place. Profile key: `BaseUrl`, on `eightfold.ai` or the employer's own address.
  - A site answers on one of two list addresses and refuses the other. The
    collector finds out which, and reads the employer's domain from the site's page.
  - A site serves ten postings a request, and a large employer can have 20,000
    open. `Locations` and `Queries` in the source narrow the list on the site's
    side. Without them the newest 3,000 are read, with a warning if there are more.
  - Postings the site marks as remote are marked `Remote` in the location.
  - Each survivor's detail gives the text and the employer's own fields, such as a
    pay range. Some replies have two fields whose names differ only by case, which
    PowerShell refuses to read, so the second one is renamed first.
  - If the list fails, the site map stands in. It has only addresses, so those rows
    have no text, pay or date, and the run logs a warning.
  - `Find-JobSweepSources.ps1` reads these URLs and probes the site; the
    careers-page finder reports one as supported.
  - 62 new regression cases (1246).
- **1.21.0** (2026-12-25): an Oracle provider.
  - Oracle Cloud HCM career sites are read from their public REST API, 100
    postings a request, with the date and every place. Profile key: `BaseUrl`, the
    site's address up to `/sites/<name>`, on `oraclecloud.com` or the employer's
    own domain.
  - The site number and the API's host come from the site's page. A name used in
    place of the number isn't refused: it returns a different list. If the page
    fails, the address is used only when it has the number itself (`CX_1`), with a
    warning.
  - Each survivor's detail gives the text and the employer's own labelled fields,
    such as a pay range or "Remote or Onsite", which often appear nowhere else.
  - Oracle's replies name no character set, which Windows PowerShell 5.1 reads as
    Latin-1. They are now read as UTF-8, so accented letters are right on both
    editions.
  - Posting numbers are short and repeat between employers, so an
    Oracle posting's id starts with the employer's host: `abcd.fa.us2/9355`.
  - `Find-JobSweepSources.ps1` reads these URLs and probes the site; the
    careers-page finder reports one as supported.
  - 44 new regression cases (1184).
- **1.20.0** (2026-12-25): a SuccessFactors provider.
  - SAP SuccessFactors career sites on the employer's own address are read from
    their search pages, and the postings read are checked against the total the
    site states. Profile key: `BaseUrl`.
  - A posting listed as "+1 more" place is kept until its own page names every
    place. That page also gives the full text.
  - Career sites with the platform's tile layout, or whose search page is built in
    the browser, are read from the site's own job feed (`/sitemap.xml`) in one
    request. The feed names one place per posting and no date, so each survivor's
    own page is still read for those. Where that page is built in the browser too,
    the date stays blank and only the first place is known.
  - If the search page fails, the feed fills in the rest, with a warning. Where
    `/sitemap.xml` only lists addresses, the posting pages are read instead.
  - A country code after a region is spelled out, so a posting in Canada ("CA")
    isn't read as California.
  - `Find-JobSweepSources.ps1` reads posting and search URLs, checks the site's
    robots.txt and probes it; the careers-page finder reports such a site as
    supported. A `careerN.successfactors.com` or `careerN.sapsf.com` sign-in link is
    still unsupported, because it doesn't name the career site.
  - The regression suite now also runs the whole scout script against a fake
    site, not only its functions one by one.
  - 77 new regression cases (1140).
- **1.19.0** (2026-12-25): a Jobvite provider.
  - Jobvite boards (`jobs.jobvite.com/<Board>`) are read from the board's public
    search pages, following its Next link, and the postings read are checked
    against the count the board states.
  - Each survivor's own page gives the date, every place, the pay fields and the
    full text. "Hybrid Remote" is not treated as remote.
  - Pay entered as an hourly rate but marked "Annually" is read as hourly.
  - If the search page fails, the board's jobs page is read instead, with a
    warning that it may leave postings out; if a posting's data block is missing,
    its text comes from the page itself.
  - `Find-JobSweepSources.ps1` reads Jobvite board and posting URLs and probes
    the board; the careers-page finder now reports Jobvite as supported.
  - Example profile documents the `Board` key.
  - The sample test summary above shows the right total.
  - The pay floor and travel limit checks in the regression suite no longer fail
    when the profile under test sets `PayFloor` or `TravelMax`.
  - 56 new regression cases (1069).
- **1.18.0** (2026-12-15): pay floor and travel limit.
  - New local-profile keys `PayFloor` (yearly) and `TravelMax` (percent). A
    posting whose stated pay tops out below the floor, or that states more
    travel than the limit, is screened out with the figures in its reason.
  - Hourly, weekly and monthly pay are worked out to a year; a range with no
    unit is judged by its size, and a monthly-sized one is left alone. The top
    of the range counts, so a band that reaches the floor is kept.
  - Both are off until set, and a posting that states neither is kept. The
    example profile sets both to `0`.
  - 27 new regression cases (1013).
- **1.17.6** (2026-12-15): licensing for clinicians and care providers is
  screened out.
  - The bare `licensing` title include let through "Licensing Senior Associate"
    at a clinic, a job licensing clinicians in new states, not managing software
    licences.
  - A new gate, built like the brand-licensing one from 1.16.2, drops a
    licensing title when the title names clinical or provider work, or the text
    has two provider-licensing words (provider network, clinicians, patients,
    state licensing boards, credentialing, payers) and no software-licensing
    word. A title naming software or IT is never judged, and no text means no
    verdict.
  - Replayed over 272 saved candidates: it drops only the clinic's two licensing
    roles and five clinical titles from September sweeps (already stopped by the
    title rules since then); both software licensing roles are kept.
  - 12 new regression cases (986).
- **1.17.5** (2026-12-15): Posted is a date for every provider.
  - 1.17.3 fixed ADP, Greenhouse and UltiPro, but iCIMS
    (`2026-12-14T15:26:24-05:00`), Rippling and Dayforce still wrote full
    timestamps, Lever wrote `createdAt` as epoch milliseconds, and a date filled
    in from a detail page skipped the conversion.
  - Every posting's Posted now goes through one converter: a timestamp keeps the
    date written in the source, and a Unix time becomes its UTC date. Text such
    as Workday's "Posted 3 Days Ago" is kept as it is.
  - 7 new regression cases (974).
- **1.17.4** (2026-12-14): the scout and finder recognise EU-hosted Greenhouse
  boards.
  - A board on `job-boards.eu.greenhouse.io` (or `boards.eu.greenhouse.io`) was
    reported as an unrecognised URL, although `boards-api.greenhouse.io` serves
    it like any other Greenhouse board. It is now offered as a Greenhouse entry
    with the same token.
  - 4 new regression cases (967).
- **1.17.3** (2026-12-14): Posted is a date on both editions.
  - PowerShell 7 turns ISO timestamps into dates while reading JSON, and those
    printed in US format with a time ("12/03/2026 22:14:00") for ADP
    (WorkforceNow and MyJobs), Greenhouse and UltiPro. Windows PowerShell 5.1
    kept the ISO text.
  - Those providers now write Posted as `yyyy-MM-dd` on both editions, and a
    date value never reaches the output in US format.
  - 15 new regression cases (963).
- **1.17.2** (2026-12-14): the summary that every test script, lint run and
  scout ends with prints one blank line after the closing RESULT bar, and the
  next script's first edition header adds none, so test and lint summaries
  are spaced the same. No sweep changes.
- **1.17.1** (2026-12-09): iCIMS postings outside the US are read as such.
  - iCIMS writes the place under "Job Locations" as `CC-City` or
    `CC-ST-City`. Only the `US-` form was read, so a London posting kept a
    blank location and passed the screen as "location not stated".
  - A non-US code now fills Location as "City, Country" (`UK-London` becomes
    "London, United Kingdom"), so `LocationExclude` can drop it. A US place in
    the same posting still wins.
  - 12 new regression cases (943).
- **1.17.0** (2026-12-09): an Ashby provider.
  - Ashby boards (`jobs.ashbyhq.com/<Board>`) are read through Ashby's public
    job-board API in one call: title, places (remote noted), posted date and
    the full text, so no detail fetch is needed.
  - `includeCompensation` adds the pay band many boards keep out of the text;
    a USD salary band goes into Pay as for other providers.
  - Unlisted postings are skipped with a warning; an answer with no jobs list
    fails the board loudly rather than reporting 0 postings.
  - `Find-JobSweepSources.ps1` reads Ashby board, posting and API URLs and
    probes the board; the careers-page finder now reports Ashby as supported.
  - Example profile documents the `Board` key.
  - 28 new regression cases (931).
- **1.16.4** (2026-12-08): building engineering titles are excluded.
  - A structural engineer for data center buildings reached the candidates on
    `infrastructure`. `TitleExclude` now drops structural, civil, mechanical
    and geotechnical engineer or design titles. Infrastructure engineer and
    data center technician titles still pass.
  - Replayed across 12,196 distinct titles since 2026-10-01: 127 match, and
    only the missed one had passed the title and location screens.
  - 5 new regression cases (903).
- **1.16.3** (2026-12-08): "Systems and Network Administrator" is a target
  title.
  - The words "and Network" split `systems administrator`, so a systems
    administrator posting was screened out as matching no target keyword.
    `TitleInclude` now matches systems and network administrator (and network
    and systems, with "and", "&" or "/", "administrator" or "admin").
  - Replayed across 12,196 distinct titles since 2026-10-01: one row changes,
    the one that was missed.
  - 5 new regression cases (898).
- **1.16.2** (2026-11-30): brand and consumer-product licensing managers no
  longer ride on `TitleProtect`.
  - `licens.*manager` is protected for software licensing, so a licensing
    manager for toys and games reached the candidates. After the detail fetch,
    a licensing title is now dropped when it names toys, games, a brand,
    consumer products, merchandise, entertainment, characters, apparel or
    promotions, or when its text has two or more brand-licensing words
    (licensees, licensed products, royalties, brand management, retail and so
    on) and no software-licensing words (software licensing, licence
    compliance, SAM, ITAM, Flexera, true-ups).
  - Titles naming IT, software, SAM, ITAM, assets or technology are never
    judged. No text means no verdict.
  - Replayed over 259 past candidates: of 9 licensing titles, only the
    toys-and-games one is dropped.
  - 14 new regression cases (893).
- **1.16.1** (2026-11-30): the degree check reads `BS or BA`, `B.S. or B.A.`
  and `BS degree`.
  - A posting that said only *"BS or BA Degree and/or equivalent working
    experience"* was read as asking for no degree. Now it reads as a degree
    with an equivalency clause; without the clause it is a stated degree, so
    `DegreeScreen` applies. `BASIC`, `BSA` and similar are not degrees.
  - Replayed over 259 past candidates: 34 change, every one a real degree
    statement (`B.S. degree in ...`).
  - 11 new regression cases (879).
- **1.16.0** (2026-11-24): an applied list.
  - `Sweeps\_applied.txt` lists postings you have applied to, one per line, as
    a `Source|ReqId` key or the posting's URL (scheme, `www.`, query and
    trailing slash are ignored when matching). A listed posting is screened
    out as `already applied` before any other screen, so it never costs a
    detail fetch. The seen-state could not do this: it only holds what the
    sweep has reported, and a req applied to from elsewhere came back as new.
  - The file is optional; unreadable lines are logged as warnings. It is
    added to `.gitignore` beside `_seen.json`.
  - 13 new regression cases (868).
- **1.15.1** (2026-11-23): real-estate asset managers no longer ride on
  `TitleProtect`.
  - `TitleProtect` keeps every *asset manager* title past the `\bmanager\b`
    exclusion so that IT and software asset managers survive, and it kept a
    housing nonprofit's property asset manager too. After the detail fetch, an
    asset-manager title is now dropped ("asset manager for property, not IT")
    when the title has a housing or real-estate word, or the text has two or
    more (affordable housing, property, multifamily, LIHTC, tenants, leasing,
    HUD, capital needs) and no IT asset word (ITAM, IT asset, software licence,
    CMDB, ServiceNow, endpoint). Titles naming IT, software, hardware, ITAM or
    licensing are never judged, and a posting with no text is kept.
  - 16 new regression cases (855).
- **1.15.0** (2026-11-23): a degree screen.
  - `DegreeScreen` in the local profile: `'drop'`, `'check'` (the default) or
    `'off'`. With `'drop'`, a posting whose text asks for a bachelor's degree
    with no equivalency clause is screened out with the reason "degree stated
    with no equivalency clause". Before this, such postings were only flagged
    with a `CHECK` note, which is still the default.
  - A misspelt value stops the run, as with `ClearanceScreen`.
  - 14 new regression cases (839).
- **1.14.0** (2026-11-23): a SmartRecruiters provider.
  - SmartRecruiters' Posting API (`api.smartrecruiters.com`) is closed to
    crawlers: its robots.txt allows only LinkedInBot. The career site
    (`careers.smartrecruiters.com/<Board>`) has no robots.txt rules and builds
    its board on the server, so the collector reads that page instead and
    never calls the API. Postings are grouped by department; the reader
    follows the board's own paging, the next page of groups and each group's
    "more" link, until every group holds the count it states, and warns when
    it falls short. The list has titles only, so each posting that passes the
    title screen gets its place, date and description from its own page's
    schema.org microdata, and the location screen runs again.
  - Profile key: `Board`, case-sensitive and often not the company name
    (`Example1`); copy it from a posting link,
    `jobs.smartrecruiters.com/<Board>/<id>-<title>`.
  - The scout reads `careers.` and `jobs.smartrecruiters.com` URLs and probes
    the board page; the careers-page finder no longer tallies SmartRecruiters
    as unsupported.
  - 45 new regression cases (825).
- **1.13.0** (2026-11-21): ADP MyJobs career sites.
  - ADP's other careers product lives at `myjobs.adp.com/<name>/cx` (ADP
    Recruiting Management) and has no WorkforceNow `cid`, so the existing ADP
    reader could not see it. An ADP source with `MyJobs='<name>'` now reads the
    site's public settings for its `myJobsToken`, then the job list from
    `my.adp.com` with that token in a header, 20 a page until the site's count
    is reached. The list carries the full description, so there is no detail
    call. Both hosts publish no robots.txt rules.
  - The scout and the careers-page finder turn a `myjobs.adp.com` URL into a
    `MyJobs` line, named after the site, instead of tallying it as
    unsupported. The source check accepts `MyJobs` in place of `Cid` and
    `CcId`.
  - 28 new regression cases (780).
- **1.12.2** (2026-11-20): the careers-page finder no longer guesses a
  website from one generic word. A guess built from the name's words skips
  the first word only when three or more words are left, and never uses a
  lone generic word such as `medical`, `college` or `county`, which had
  pointed employers at unrelated sites. With no city to check, a page now has
  to name every word of the employer, not half. 6 new regression cases (752).
- **1.12.1** (2026-11-20): housing support and NICU titles are excluded. The
  first sweep of the boards the careers-page finder found put a housing
  agency's "Housing Support Specialist" and a hospital's "NICU Support
  Specialist" on the candidate list on `support specialist`. Replayed across
  14,436 past titles, `housing support` drops only that title and every NICU
  title is clinical. Bare `housing` is left out, because a university housing
  department hires IT staff. 5 new regression cases (746).
- **1.12.0** (2026-11-20): wider industry scope for the employer list.
  - `Discovery.IndustryExclude`: regular expressions matched against the
    `industry` column. A match is dropped whichever dataset or CSV named it,
    printed as `industry excluded:`, and counted in the summary. For kinds of
    employer you never want, such as consultancies, managed-service providers
    or aerospace.
  - Your own CSVs (`Discovery.ExtraCsv`) keep a non-blank `source_dataset`
    value, such as `manual`, so hand-kept rows stay distinguishable, and a
    non-blank `in_zone` (true or false) wins over the ZIP and city test.
  - Nonprofits in NTEE groups H and U are labelled `research institute
    (medical)` and `research institute (science and technology)`.
  - 19 new regression cases (741).
- **1.11.1** (2026-11-20): client-care support titles are excluded. The
  first dry run of the boards the careers-page finder found put crisis, client,
  family, resident and clinical support specialists from human-services
  agencies on the candidate list on `support specialist`, and credit unions
  post branch roles as "Member Support Specialist". Replayed across 13,841 past
  titles, the new patterns drop 39 and no IT title. Client support with IT,
  technical, desktop, computer or systems in the title is kept. 13 new
  regression cases (722).
- **1.11.0** (2026-11-19): careers-page finder in the scout.
  - `Find-JobSweepSources.ps1 -EmployerCsv` takes an employer list and finds
    each careers page from `careers_url`, the `website`'s careers link, or a
    guessed website that names the employer and its city.
  - Reads the applicant-tracking system behind the page. Supported ones go on
    to the usual probe; others are named and tallied (`unsupported ATS`).
    Statuses for the rest: no website found, no careers link found, needs a
    browser, no ATS found, blocked by robots.
  - robots.txt is checked for every employer site; one request a second.
  - Every row is written to `finder-<date>.csv` beside the list.
  - The scout reads legacy Dayforce `usNN.dayforcehcm.com/CandidatePortal` URLs.
  - Two employers that share a board (a parent and an affiliate) get one
    paste line; the second is reported as `same board as above`.
  - 32 new regression cases (709).
- **1.10.1** (2026-11-19): `Discovery.NameExclude` for the employer list.
  - Regular expressions matched against the employer name, in any case. Each
    match is dropped, printed as `name excluded: <name> (<pattern>)` and
    counted in the summary, so nothing disappears silently.
  - An invalid pattern stops the run before any download, naming the pattern.
  - The example profile documents the key with two fictional patterns.
  - 9 new regression cases (677).
- **1.10.0** (2026-11-19): employer discovery, `Find-JobSweepEmployers.ps1`.
  - Reads three public datasets for one state: the IRS Exempt Organizations
    Business Master File (nonprofits, by revenue), the NCUA quarterly call
    report (credit unions, by total assets) and the FDIC BankFind API (banks,
    by total assets). Your own CSVs add employers no dataset covers.
  - Keeps employers above a size floor whose ZIP or city is in your zone, marks
    the ones already in your profile, merges the same employer from two
    datasets, and writes `Sweeps\employers-<date>.csv`.
  - Robots.txt is read before every request (including files with bare CR line
    endings) and a disallowed path is reported, not fetched.
  - New `Discovery` profile key for the state, the zone and the size floors.
  - 57 new regression cases (668).
- **1.9.1** (2026-11-19): ADP employers on `workforcenow.cloud.adp.com`.
  - Some WorkforceNow employers live on ADP's `.cloud.` host, and the plain
    `workforcenow.adp.com` host answers 404 for them. An ADP source can now
    carry `AdpHost='https://workforcenow.cloud.adp.com'`; only the two ADP
    hosts are accepted.
  - Failover: when the first page of an ADP list gets a 404, the collector
    tries the other ADP host once. If that answers, the run carries on there
    and logs a warning naming the `AdpHost` to set.
  - The scout keeps the `.cloud.` host from a careers URL instead of dropping
    it, and the source check flags an `AdpHost` that is not an ADP host.
  - 27 new regression cases (611).
- **1.9.0** (2026-11-19): an ApplicantPro provider (`<tenant>.applicantpro.com`,
  now sold as isolved Talent Acquisition).
  - The board's `/jobs/` page is built in the browser, so its HTML holds no
    postings. It does hold the board's domain id, and the collector asks
    `/core/jobs/<domainId>` for the list as JSON, the same call the page makes.
    The list gives title, city, state, workplace type, pay range and start date.
  - Each posting's own page carries a schema.org JobPosting block, which the
    detail pass reads for the full description. The pay range the employer
    filled in wins over pay found in the text.
  - Failover: when the list does not answer, the tenant's sitemap names every
    open posting, and each posting's page gives its title, place, date and pay.
    It costs one request per posting, but the board is not lost.
  - "Fully remote" postings are marked Remote; "Work from home flexibility" is
    hybrid and keeps its city.
  - The scout reads ApplicantPro URLs and probes them. Profile key: `Tenant`
    (the subdomain); `DomainId` is optional.
  - 62 new regression cases (584).
- **1.8.5** (2026-11-19): aerospace engineering titles are excluded. A space
  company's board put avionics, spacecraft, fluid, RF and similar engineers on
  the candidate list on `systems engineer` every week. Replayed against 37
  screened runs, the new words drop 53 of that board's 71 past candidates and
  no IT title. `launch`, bare `lunar` and `verification` are left out because
  each one dropped a real IT title. 28 new regression cases (522).
- **1.8.4** (2026-11-19): well-being and wellness titles are excluded. A
  hospital's "Well-being Support Specialist" reached the candidate list on
  `support specialist`. In past sweeps, well-being and wellness titles were
  patient care, staff wellness or benefits roles, never IT. 7 new
  regression cases (494).
- **1.8.3** (2026-11-18): fixes from the first week of 1.8.2 runs.
  - Microsoft's "Technical Support Engineer" posts in the
    `[Technical Support Engineering]` discipline are its customer support
    organisation, so they are now excluded. Three had reached the candidate list on
    `support engineer` in one run. The rule is scoped to that title in that
    discipline. The same discipline tag also carries other kinds of post, and
    "Technical Support Engineer" at other employers is still a target.
  - A Microsoft query that runs out of retries in the first pass is queued
    for the retry pass, so its give-up is now logged as a warning. An error
    is logged only when the retry fails too. Before this, a run whose retry
    pass recovered every query still reported errors and read as incomplete.
    The retry pass now ends with one line, `Microsoft complete` or
    `Microsoft INCOMPLETE`.
  - `-NoTypeInformation` is passed to `Export-Csv` only on Windows
    PowerShell 5.1. PowerShell 7.7 warned on every run that it is obsolete,
    and 6+ never writes the type line anyway.
  - 11 new regression cases (487). The README test-banner example now shows
    the right totals; it still said 908 after 1.8.1.
- **1.8.2** (2026-11-16): the 1.8.1 code under a new release number. The
  first `v1.8.1` tag was pushed on the wrong commit and deleted, and with
  immutable releases a deleted release's tag name can't be reused, so 1.8.1
  has no release. No code changes.
- **1.8.1** (2026-11-16): fixes from the 11 and 16 Nov sweep logs.
  - A Microsoft query that runs out of 429 retries is no longer lost. It is
    queued, and after every other source has run it is read again from the
    row where it stopped. The retry waits until `RetryCoolOffSec` (default
    120 s, set on the Microsoft source) has passed since the last failure.
    Each queued query ends as `recovered on retry`, or is named
    `NOT COLLECTED this run` or `only partly collected` as before.
  - On PowerShell 7.4 and later, `-TimeoutSec` limits only the connection, so
    a response body that stopped arriving could hold the run indefinitely. One
    Workday board took 107 minutes this way. Requests in the collector and the
    scout now also set `-OperationTimeoutSeconds`. Windows PowerShell 5.1 is
    unchanged, because its `-TimeoutSec` already covers the whole request.
  - 22 new regression cases (476). The Microsoft loop and the retry pass are
    tested against a fake API that throttles a page on demand.
- **1.8.0** (2026-11-13): a Paylocity provider, and one summary style for
  every test run.
  - Paylocity's documented job feed needs a key each employer keeps private,
    so the collector reads the public board page
    (`recruiting.paylocity.com/recruiting/jobs/All/<BoardId>`), which carries
    the job list as JSON. Internal-only postings are left out. A board page
    without that JSON is reported as an error, not as a quiet week.
  - Postings that survive the title and location screen get their full
    description and pay from their own page. The employer's Salary
    Description wins over pay found in the text.
  - The scout reads Paylocity board URLs (including other
    `*recruiting.paylocity.com` hosts) and names the source from the URL.
  - The filter suite, lint and the scout end with a coloured summary banner
    (`JobSweep.Summary.ps1`). A check that throws is counted as a failure and
    the summary still prints. `Test-JobSweepLint.ps1 -BothEditions` lints on
    both editions with one summary.
  - 39 new regression cases (454), with the Paylocity loop tested against
    fake board and posting pages.
- **1.7.0** (2026-11-10): a Rippling provider (`ats.rippling.com`).
  - The paged v2 list is read first, one row per posting with each location.
    If it fails, the older v1 list is the failover; it repeats a posting once
    per location, so rows are merged by id and the locations joined.
  - A remote location puts `Remote` in front of the location, as Dayforce does,
    unless a location already starts with it.
  - The lists carry no description, pay or date. Postings that survive the
    title and location screen get them from their own record. Pay stated in
    the text wins; otherwise `payRangeDetails` gives it, with pay by location
    tier shown as the lowest start to the highest end.
  - The scout reads `ats.rippling.com/<Board>` URLs, keeping the slug's case,
    and probes Rippling by name as `<slug>` and `<slug>-careers`.
  - 40 new regression cases (415), with the Rippling loop tested against a
    fake API for paging, failover, merging and a failed detail call.
- **1.6.2** (2026-11-10): README: a How this is built section on how
  JobSweep is written, reviewed, tested and released. No code changes.
- **1.6.1** (2026-11-09): collector fixes from a week of sweep logs.
  - A Workday row with no `title` threw under StrictMode and lost the whole
    tenant. Workday, Greenhouse and Lever now skip and count such rows, and
    Microsoft rows are read the same way.
  - A 429 without Retry-After now waits 15, 30, 60, 60 s instead of 2, 4, 8,
    16. Retry-After is read as an HTTP-date as well as seconds.
  - A Microsoft query that fails is logged as `NOT COLLECTED this run`.
  - `UNDER-COLLECTED` now fires only when rows are missing beyond the ones
    skipped for having no path or title.
  - `\bapplications?\s+analyst` added to the title screen. Replayed
    across 28 screened runs, it keeps 6 more rows.
  - 23 new regression cases (375). The Workday, Greenhouse and Lever loops are
    now tested against a fake API.
- **1.6.0** (2026-11-03): `Find-JobSweepSources.ps1`, a source scout. It reads
  careers URLs for all seven ATS providers, guesses slugs from company names and
  probes Greenhouse, Lever and Dayforce, counts postings and title matches, skips
  sources already in the profile, and prints paste-ready `Sources` lines. The
  example profile's Workday and iCIMS entries now use the keys the collector
  reads (`WdHost`, `BaseUrl`); the old `Dc` and `Token` keys could never answer.
  A new check fails any source missing a key its provider needs. 38 new
  regression cases (352).
- **1.5.0** (2026-11-03): a clearance screen. `ClearanceScreen` in the local
  profile is `'drop'`, `'check'` (the default) or `'off'`, and the example profile
  asks it as a question. A posting that requires an active Secret, Top Secret or
  TS/SCI clearance is dropped or flagged to match; one that offers a path to a
  clearance, or only prefers one, is always kept with a `CHECK` note. A misspelt
  value stops the run. 22 new regression cases (314).
- **1.4.0** (2026-11-03): a Dayforce provider (`jobs.dayforcehcm.com`). It
  fetches a CSRF token in a web session, pages the search 25 at a time, reads
  the full description and every location (a virtual location reads as Remote),
  and fetches pay from the detail call only when the text gives none.
  `Invoke-Json` takes `-Headers` and `-WebSession`. The `-BothEditions` summary
  now shows the profiles used and the pass, fail and skipped counts for each
  edition. A `-Source` that matches no profile entry is now an error, not
  "No postings retrieved". 22 new regression cases (292).
- **1.3.12** (2026-11-03): an example tracking board,
  `docs/example-board.html`, for a fictional job seeker in Westmark, with two
  screenshots in the README's tracking-board section. Every name and figure on
  it is invented. No code changes.
- **1.3.11** (2026-11-03): pay is read from five more shapes. A check of every
  real sweep found `Pay` blank on 47 postings that stated it: HTML with an
  `&mdash;` between the figures, a minimum and a maximum on separate lines,
  `$70k to $150k`, an hourly band whose unit comes first, and `USD` before each
  figure. Sign-on bonuses, revenue and placeholder bands still read as no pay,
  and 12 new regression cases hold both sides. The tracking-board prompt now
  reads a blank `Pay` from the posting text, flags a blank `Location` for
  review, and asks for a threshold on each nice-to-have.
- **1.3.10** (2026-10-31): the tracking-board prompt stores a Date posted on
  every card, and a filter that depends on today's date, such as "Posted this
  week", is worked out by the page each time it loads instead of being saved
  with the card. A saved answer went stale within a week, and later runs never
  corrected it, because existing cards are never re-judged.
- **1.3.9** (2026-10-23): `CLAUDE.md` holds the repo's rules for Claude Code
  sessions: review before commit, versioning, signed releases, tests on both
  editions, and privacy. Personal instructions stay in `CLAUDE.local.md`.
- **1.3.8** (2026-10-22): privacy pass. The example profile and tests use a
  fictional state (Westmark) instead of a real region, and checks that name it
  are skipped, and counted, against your own profile. A blocked remote posting
  now reads "excludes your state of residence" instead of naming Washington,
  and iCIMS locations parse for every US state, not five western ones.
  `.gitignore` covers copies of private files, filled-in prompt copies and a
  local tracking board. New README section on using the tracking-board prompt.
- **1.3.7** (2026-10-22): `Test-JobSweepLint.ps1` runs PSScriptAnalyzer exactly
  as CI does, and a new lint job runs it on Windows PowerShell 5.1 and
  PowerShell 7, failing on errors and warnings.
- **1.3.6** (2026-10-22): lints clean under PSScriptAnalyzer
  (`PSScriptAnalyzerSettings.psd1`). Empty `catch` blocks now log a reason
  with `Write-Verbose`; no behaviour change unless run with `-Verbose`.
- **1.3.5** (2026-10-22): `SECURITY.md` explains how to report a
  vulnerability privately, and `.github/dependabot.yml` has Dependabot check
  the workflow's GitHub Actions for updates weekly.
- **1.3.4** (2026-10-21): `CLAUDE.local.md` is gitignored, so personal
  Claude Code instructions (local paths, your own workflow) stay out of the
  repository.
- **1.3.3** (2026-10-21): the tracking-board prompt gains three rules learned
  from retrofitting a real board: date added is never later than date
  applied, tags wrap so nothing is wider than a phone screen, and Claude
  checks the strong-match threshold after scoring and suggests a better one.
- **1.3.2** (2026-10-21): the test workflow uses `actions/checkout@v7`, which
  runs on Node 24; v4 ran on the deprecated Node 20.
- **1.3.1** (2026-10-21): GitHub Actions runs `Test-JobSweepFilters.ps1
  -BothEditions` on every push to `main` and every pull request.
- **1.3.0** (2026-10-21): `prompts/build-tracking-board.md`, a Claude prompt
  that turns your sweeps and your criteria into a job tracking board -- local
  HTML or a claude.ai artifact -- with scored cards, a progress track, an
  Ended track (Passed / Rejected / Closed), pay normalised to an annual
  figure, sorts, filters and locked-by-default card editing.
- **1.2.3** (2026-10-20): `Test-JobSweepFilters.ps1 -BothEditions` runs the
  suite under Windows PowerShell 5.1 and PowerShell 7 and fails if either
  fails or is missing.
- **1.2.2** (2026-10-20): changelog wording only.
- **1.2.1** (2026-10-20): a profile that fails to load (missing file, unknown
  key) now reports that error and exits 2, instead of
  "Write-Log is not recognized".
- **1.2.0** (2026-10-20): no personal path in the script. `OutputRoot` is a
  local profile key; with none set, output goes beside the script.
- **1.1.0** (2026-10-20): default `-OutputRoot` changed to a new folder
  (superseded by 1.2.0).
- **1.0.0**: initial release.

## Licence

Apache-2.0. See [LICENSE](LICENSE).
