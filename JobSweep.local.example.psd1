# --------------------------------------------------------------------------
# JobSweep.local.example.psd1 -- a starting point for your own geography
# --------------------------------------------------------------------------
# Initialize-JobSweep copies this to JobSweep.local.psd1 for you to edit. THE REAL FILE IS GITIGNORED AND SHOULD
# STAY THAT WAY: it says where you are willing to travel to and which employers
# you are watching. Both are private, and a published Sources list is a map of
# your job search.
#
# Any key omitted here falls back to the built-in default in the script.

@{

# Where Sweeps\ is written. Optional: omit it and output goes beside this file.
# The folder must already exist. %VAR% references are expanded; -OutputRoot on
# the command line overrides this.
# OutputRoot = '%USERPROFILE%\Documents\JobSweep'

# Hard out, wherever the posting claims to be. Country and region names.
LocationExclude = @(
    'canada','ontario','toronto','vancouver, bc',
    'united kingdom','england','london, uk','ireland','dublin',
    'india','philippines','singapore',
    'australia','mexico','costa rica','colombia','brazil','germany','france',
    'spain','poland','romania','netherlands','israel','japan','china','korea',
    'emea','apac','latam'
)

# Onsite only -- a genuinely remote posting filed under one of these still passes.
# This is your commute boundary. Name the suburbs and satellite cities you will
# NOT travel to; a bare state or metro name in LocationInclude lets everything
# else through.
CommuteExclude = @(
    # NAMESAKES. If your state shares its name with a city elsewhere, a bare state
    # name in LocationInclude lets that city through -- Washington and Washington,
    # DC are the classic pair. Name the namesake HERE rather than in
    # LocationExclude, because a genuinely remote posting filed under it is still
    # a remote posting. Keep the US-xx- form too: several ATS platforms emit
    # location that way. Harmless if your state has no namesake.
    'washington, dc','washington dc','district of columbia','us-dc-',
    # Replace the rest with the suburbs and satellite cities YOU will not travel
    # to. A bare state name in LocationInclude lets every city through unless it
    # is named here -- one large health system can put 1,400 reqs through that gap.
    'springfield','rivertown','north fork','lakeside','fairview',
    'westbrook','eastvale','pineburg','harbor city'
)

# An ONSITE posting must match one of these. Keep it tight: a bare state name
# means any city in that state passes unless CommuteExclude names it.
#
# Worked example: Westmark (WM) is a FICTIONAL state, and every town in this
# file is invented. Replace them all with your own. Harborview is the core
# city; Brookfield and Millbrook are only partly in reach (see WorksiteCheck).
LocationInclude = @(
    'harborview','brookfield','millbrook','westmark','wm,'
)

# ---- WORKSITE CHECK: cities too coarse to decide from (optional) ----
#
# A posting carries a city, never a street address. If part of a city is in
# scope for you and part is not, you cannot screen it -- so FLAG it instead of
# dropping it. Cities named here get "CHECK:" appended to the reason, so the
# posting reaches you with the question attached rather than disappearing.
#
# WorksiteCheckNote is the question you want asked. Leave it blank for a generic
# one. Leave the list empty if your whole metro is either in or out.
WorksiteCheck = @('brookfield','millbrook')
WorksiteCheckNote = 'confirm the worksite is within reach of your usual transit route'

# ---- REGION CHECK: strings that name no city at all (optional) ----
#
# "Greater Harborview Area" is not a city, and no city rule can judge it. Left
# alone it either matches LocationInclude on a substring and passes with no
# flag, or matches nothing and is dropped -- both silently wrong, in opposite
# directions. Phrases listed here are flagged instead, whichever way they lean.
#
# This runs AFTER CommuteExclude (a region naming an excluded city is fairly
# dropped) and BEFORE LocationInclude (so a substring cannot pre-empt it).
RegionCheck = @(
    'greater harborview','harborview metropolitan','harborview metro','harbor bay',
    'eastshore','greater eastshore','harbor county','western westmark',
    'north coast'
)
RegionCheckNote = 'a region was named instead of a city -- confirm which office this role sits at'

# What makes a remote posting's text read as "not in your state after all".
# These are regexes run against the posting body. Replace 'westmark' with the
# state you live in -- this is the clause that hides inside a Remote listing.
RemoteBlock = @(
    'not\s+(?:currently\s+)?(?:able\s+to\s+)?(?:hire|employ|consider)[^.]{0,80}westmark',
    '(?:excluding|except|not\s+available\s+in|unable\s+to\s+hire\s+in)[^.]{0,80}\bwestmark\b',
    'westmark[^.]{0,40}(?:not\s+eligible|are\s+excluded|is\s+excluded)',
    'residents?\s+of[^.]{0,60}westmark[^.]{0,40}(?:not|ineligible)'
)

# ---- PHYSICAL REQUIREMENTS ----
#
# Postings stating a lifting figure ABOVE this are screened out; a figure at or
# below it is treated as the accessibility boilerplate that rides along on plenty
# of ordinary desk jobs. Raise it to switch the screen off in practice, lower it
# to tighten. Unambiguous "physically demanding" language screens out regardless.
LiftingLimitLb = 50

# ---- PAY FLOOR AND TRAVEL LIMIT (1.18.0) ----
#
# Both are off (0) unless set. PayFloor is a YEARLY figure: a posting whose
# stated pay tops out below it is screened out (hourly pay counts at 2,080 hours).
# TravelMax is a percentage: a posting stating more travel than this is screened
# out. A posting that states no pay, or no travel figure, is always kept.
PayFloor  = 0
TravelMax = 0

# ---- SECURITY CLEARANCE ----
#
# A QUESTION ONLY YOU CAN ANSWER: will you take a job that needs an active Secret,
# Top Secret or TS/SCI clearance you do not already hold? Contractor and agency
# boards can carry hundreds of these, so decide before your first sweep.
#
#   'drop'  -- screen out postings that REQUIRE one
#   'check' -- keep them, with a CHECK note in the reason (the default)
#   'off'   -- no clearance screening at all
#
# Whatever you choose, a posting that offers a PATH to a clearance ("ability to
# obtain", "must obtain within 90 days") or only prefers one is kept with a CHECK
# note, because that is a door rather than a wall. Public Trust is not covered.
ClearanceScreen = 'check'

# ANOTHER ONE ONLY YOU CAN ANSWER: will you apply where a bachelor's degree is
# required with no equivalency clause ("or equivalent experience", "in lieu
# of") and you don't hold one?
#
#   'drop'  -- screen those postings out (they stay in screened.csv)
#   'check' -- keep them, with a CHECK note in the reason (the default)
#   'off'   -- no degree note at all
#
# The degree is read from prose and can be misread, so 'check' is the safe
# start; move to 'drop' once the notes have shown you they are right.
DegreeScreen = 'check'

# ---- EMPLOYER DISCOVERY (Find-JobSweepEmployers.ps1) ----
#
# Optional. Find-JobSweepEmployers.ps1 reads public datasets (IRS nonprofits,
# NCUA credit unions, FDIC banks) for one state, keeps the employers above the
# size floors whose address is in your zone, and writes Sweeps\employers-<date>.csv
# for the source scout. The zone is yours, so it lives here, not in the script.
#
#   State             two-letter state for the datasets ('WM' is the fictional
#                     example state, so the datasets find nothing for it)
#   ZoneZipPrefixes   ZIP prefixes in your zone ('000' = 00000-00099; this example uses unassigned ZIPs)
#   ZoneZips          single ZIPs to add
#   ZoneCities        city names to add (mailing address city)
#   ZoneExclude*      ZIPs or cities to drop even when a rule above takes them in
#   Min*              size floors in dollars: nonprofit revenue, credit union
#                     and bank assets
#   NteeExclude       nonprofit NTEE codes or major groups to drop ('X' religion)
#   IrsSubsections    501(c) subsections to keep ('03' charities); benefit trusts
#                     and union funds report big revenue but employ few people
#   NameExclude       regular expressions matched against the employer name,
#                     any case; a match is dropped from the list. For fundraising
#                     arms, grantmakers and pass-through funds that employ few
#                     people, and for units that hire through a parent's board.
#                     Anchor a pattern (^...$) to drop one name, not a family.
#   IndustryExclude   regular expressions matched against the industry column,
#                     any case; a match is dropped whichever dataset named it.
#                     For kinds of employer you never want, such as consultancies.
#   ExtraCsv          your own CSVs (company, website, industry, city, zip) for
#                     employers no dataset covers, such as public agencies. A
#                     source_dataset column is kept when set (for example 'manual'),
#                     and an in_zone column (true or false) wins over ZIP and city
Discovery = @{
    State                = 'WM'
    ZoneZipPrefixes      = @('000')
    ZoneZips             = @()
    ZoneCities           = @('Harborview')
    ZoneExcludeZips      = @()
    ZoneExcludeCities    = @('Eastgate')
    MinNonprofitRevenue  = 10000000
    MinCreditUnionAssets = 100000000
    MinBankAssets        = 500000000
    NteeExclude          = @('X')
    IrsSubsections       = @('03')
    NameExclude          = @('^(the )?harborview community fund$', 'hospital foundation$')
    IndustryExclude      = @('consult', '\bmsp\b|managed (it )?services', 'aerospace')
    # ExtraCsv           = @('%USERPROFILE%\Documents\JobSweep\employers-extra.csv')
}

# ---- THE EMPLOYER LIST ----
#
# Every entry is one applicant-tracking-system tenant. The Token, Tenant, Cid,
# CcId and BoardId values below are PLACEHOLDERS -- replace them with real ones.
#
# Where to find each:
#   Greenhouse  boards.greenhouse.io/<Token>            -- Token is in the URL
#   Lever       jobs.lever.co/<Token>                   -- Token is in the URL
#   Workday     <Tenant>.<Dc>.myworkdayjobs.com/<Site>  -- all three in the URL
#   iCIMS       careers-<Token>.icims.com               -- Token is in the host
#   UltiPro     <Tenant>.ultipro.com, BoardId is the opportunity GUID
#   ADP         Cid and CcId are query parameters on the careers URL
#               AdpHost only when the URL is on workforcenow.cloud.adp.com
#   Dayforce    jobs.dayforcehcm.com/en-US/<Namespace>/<Board>/jobs -- both in the URL
#   Rippling    ats.rippling.com/<Board>/jobs           -- Board is in the URL, case and all
#   Paylocity   recruiting.paylocity.com/recruiting/jobs/All/<BoardId> -- the GUID in the board URL
#   ApplicantPro <Tenant>.applicantpro.com/jobs/          -- Tenant is the subdomain
#   SmartRecruiters careers.smartrecruiters.com/<Board>  -- Board is in the URL, case and all
#   Ashby       jobs.ashbyhq.com/<Board>                -- Board is in the URL
#   Jobvite     jobs.jobvite.com/<Board>/jobs           -- Board is in the URL
#   SuccessFactors BaseUrl is the employer's own career site, https://jobs.<employer>.com
#   Oracle      BaseUrl is the career site's address up to and including /sites/<name>
#   Eightfold   BaseUrl is https://<co>.eightfold.ai or the employer's own address for the site
#   Taleo       BaseUrl is https://<co>.taleo.net/careersection/<section>
#
# Start with five or six employers you would actually work for, confirm the
# sweep returns their postings, then grow the list.
Sources = @(

    # ---- Greenhouse: boards-api.greenhouse.io/v1/boards/<Token>/jobs?content=true
    @{ Provider='Greenhouse'; Company='Example Biotech';     Token='example-biotech' }
    @{ Provider='Greenhouse'; Company='Example Cloud Co';    Token='example-cloud' }

    # ---- Lever: api.lever.co/v0/postings/<Token>?mode=json
    @{ Provider='Lever';      Company='Example Fintech';     Token='example-fintech' }

    # ---- Workday: <WdHost>/wday/cxs/<Tenant>/<Site>/jobs. WdHost is the tenant host
    #      (https://<tenant>.wdN.myworkdayjobs.com) or the shared https://wdN.myworkdaysite.com
    @{ Provider='Workday';    Company='Example Health';      WdHost='https://examplehealth.wd1.myworkdayjobs.com'; Tenant='examplehealth'; Site='External' }

    # ---- iCIMS: BaseUrl is the careers host -- read the sitemap, the title is in the slug
    @{ Provider='iCIMS';      Company='Example Bank';        BaseUrl='https://careers-examplebank.icims.com' }

    # ---- UltiPro: recruiting.ultipro.com, BoardId is the opportunity GUID
    @{ Provider='UltiPro';    Company='Example Legal';       Tenant='EXA1001EXAMP'
       BoardId='00000000-0000-0000-0000-000000000000' }

    # ---- ADP WorkforceNow: Cid and CcId come off the careers URL
    @{ Provider='ADP';        Company='Example Manufacturing'
       Cid='00000000-0000-0000-0000-000000000000'; CcId='19000101_000001' }

    # ---- ADP MyJobs: myjobs.adp.com/<MyJobs>/cx/job-listing, the name after the host
    @{ Provider='ADP';        Company='Example Port Services'; MyJobs='examplecareers' }

    # ---- Dayforce: jobs.dayforcehcm.com/api/geo/<Namespace>/jobposting/search
    # Board defaults to CANDIDATEPORTAL, the name most employers use.
    @{ Provider='Dayforce';   Company='Example Logistics';   Namespace='examplelogistics'; Board='CANDIDATEPORTAL' }

    # ---- Rippling: api.rippling.com/platform/api/ats/v2/board/<Board>/jobs
    # The slug is case-sensitive; copy it from the careers URL as it appears.
    @{ Provider='Rippling';   Company='Example Robotics';    Board='example-robotics-careers' }

    # ---- Paylocity: the public board page recruiting.paylocity.com/recruiting/jobs/All/<BoardId>
    # A posting URL (/Recruiting/Jobs/Details/<id>) does not name the board; open the
    # employer's careers page or the posting's "view all jobs" link to find it.
    @{ Provider='Paylocity';  Company='Example Clinic';      BoardId='00000000-0000-0000-0000-000000000000' }

    # ---- ApplicantPro (isolved Talent Acquisition): <Tenant>.applicantpro.com/core/jobs/<domainId>
    # The collector reads the domain id off the /jobs/ page; DomainId='<n>' pins it if needed.
    @{ Provider='ApplicantPro'; Company='Example Credit Union'; Tenant='examplecu' }

    # ---- SmartRecruiters: the public board page careers.smartrecruiters.com/<Board>
    # (the Posting API on api.smartrecruiters.com is closed to crawlers by robots.txt).
    # Board is case-sensitive and may differ from the company name, Example1 for
    # instance: copy it from a posting link, jobs.smartrecruiters.com/<Board>/<id>-<title>.
    @{ Provider='SmartRecruiters'; Company='Example Outfitters'; Board='ExampleOutfitters1' }

    # ---- Ashby: api.ashbyhq.com/posting-api/job-board/<Board>?includeCompensation=true
    # Board is the first part of the path on jobs.ashbyhq.com/<Board>/<posting id>.
    @{ Provider='Ashby'; Company='Example Analytics'; Board='exampleanalytics' }

    # ---- Jobvite: the public search pages jobs.jobvite.com/<Board>/search
    # Board is the first part of the path on jobs.jobvite.com/<Board>/job/<id>. An
    # employer may also have an internal board (<name>-internal): use the public one.
    @{ Provider='Jobvite'; Company='Example Law Group'; Board='examplelaw' }

    # ---- SuccessFactors (SAP): the employer's own career site, <BaseUrl>/search/
    # Postings there look like <BaseUrl>/job/<City-Title-ST-zip>/<long number>/. A
    # careerN.successfactors.com link is the sign-in side, not the career site.
    # On sites that build their list in the browser, the job feed is read instead.
    @{ Provider='SuccessFactors'; Company='Example Energy'; BaseUrl='https://jobs.energy.example.com' }

    # ---- Oracle Cloud HCM: a career site, up to and including /sites/<name>
    # Either on oraclecloud.com, as here, or on the employer's own domain, such as
    # https://careers.<employer>.com/en/sites/<name>. One employer can have several
    # sites (students, experienced staff): use the one you would apply through.
    @{ Provider='Oracle'; Company='Example Hospital'; BaseUrl='https://abcd.fa.us2.oraclecloud.com/hcmUI/CandidateExperience/en/sites/CX_1' }

    # ---- Eightfold: https://<co>.eightfold.ai, or the employer's own address
    # The site serves ten postings a request, so name your area in Locations: the
    # site's own search then also returns postings it counts as remote. Leave it out
    # to read the whole list, up to 3000. Queries (words to search for) narrows it
    # further, and is optional. Domain is needed only if the site's page can't be read.
    @{ Provider='Eightfold'; Company='Example Coffee'; BaseUrl='https://examplecoffee.eightfold.ai'; Locations=@('Harborview, WM, United States') }

    # ---- Taleo: https://<co>.taleo.net/careersection/<section>
    # The section is the part of the address before /jobsearch.ftl or /jobdetail.ftl.
    # An employer can have several (staff, students, internal): use the public one.
    # Queries (words to search for) is optional and works on newer sections only.
    @{ Provider='Taleo'; Company='Example Builders'; BaseUrl='https://examplebuilders.taleo.net/careersection/2' }
)

}
