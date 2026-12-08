#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester reads BeforeDiscovery variables through -ForEach.')]
param()

BeforeDiscovery {
    $ruleFixtures = @(Get-ChildItem (Join-Path $PSScriptRoot 'fixtures' 'rules') -Filter '*.json' | ForEach-Object {
            @{ Name = $_.BaseName; Path = $_.FullName }
        })
    # The ten golden PRs from the Phase 0 history. Check and Evidence describe the failure that the
    # commit named in Fix actually repaired.
    $golden = @(
        @{ File = '5731-e22b8dea2'; RuleId = 'gate-t1-changes-requested'; Check = 'merge-approval|evaluate'; Evidence = 'changes-request outstanding from Quality'; Fix = 'test(t/936): pin the path anchor ... (the tests Quality asked for)' }
        @{ File = '5725-c9ddd4d5c'; RuleId = 'gate-consult-hold-label'; Check = 'consult-hold-guard'; Evidence = "carries the 'consult-hold' label"; Fix = 'hold cleared after the consult; next push went green' }
        @{ File = '5723-8d0b84005'; RuleId = 'gate-t1-approval-missing'; Check = 'merge-approval'; Evidence = 'no reviewer-App approval review at 8d0b84005'; Fix = 'approval given at the new head' }
        @{ File = '5712-f591e07a9'; RuleId = 'infra-github-api-rate-limit'; Check = 'tier-check'; Evidence = 'RATE-LIMITED'; Flaky = $true; Fix = 'none in code: checks passed once the quota reset' }
        @{ File = '5705-69a7fd349'; RuleId = 'h-test-powershell-*'; Check = 'test-powershell \(\d\)'; Evidence = '\[-\] gate false \+ account broken'; Fix = 'test(t/463): apply the MSYS path rewrite only for drive-letter paths (tests/DeployAzureStagingDataPreflight.Tests.ps1)' }
        @{ File = '5690-f6b24eaf7'; RuleId = 'h-test-electron-vitest-*'; Check = 'test-electron-vitest \(2\)'; Evidence = 'repairSnapshotMojibake|damaged snapshot'; Fix = 'feat(t/874): repairSnapshotMojibake repairs the encodable stretches (lib/sanitize/repairSnapshotMojibake.ts)' }
        @{ File = '5637-9e5cba5ed'; RuleId = 'h-contrast-check-*'; Check = 'contrast-check'; Evidence = 'contrast findings \(\d+\) exceeded ceiling'; Fix = 'fix(t/809): synthesis strip camp fills resolve per theme, clearing the contrast findings' }
        @{ File = '5616-2a313e5f1'; RuleId = 'security-codeql-new-alerts'; Check = 'CodeQL'; Evidence = 'new alert'; Fix = 'fix(t/776): linear version-spec check (CodeQL js/redos)' }
        @{ File = '5498-6ee8d1c5f'; RuleId = 'h-test-electron-taxonomy-editor-*'; Check = 'test-electron \(taxonomy-editor\)'; Evidence = 'dependency violation'; Fix = 'refactor(t/418): move the dump redactor to lib/flight-recorder (removes the forbidden import)' }
        @{ File = '5073-165436361'; RuleId = 'h-renderer-tsc-*'; Check = 'renderer-tsc'; Evidence = 'error TS\d+'; Fix = 'fix(debate-workspace): claim-map Design fixes (TaxonomyRefs.tsx type error)' }
    )
}

BeforeAll {
    $script:Module = Import-Module (Join-Path $PSScriptRoot '..' 'PRDoctor.psd1') -Force -PassThru
    $script:Rules = & $script:Module { Import-PRDRulePack -Force }

    function Invoke-TestDiagnosis {
        param($Data, [switch]$IncludeCascading)
        & $script:Module { param($d, $r, $c) Get-PRDDiagnosisObject -Data $d -Rule $r -IncludeCascading:$c } $Data $script:Rules $IncludeCascading.IsPresent
    }
    function Get-GoldenData {
        param([string]$Name)
        Get-Content (Join-Path $PSScriptRoot 'fixtures' 'golden' "$Name.json") -Raw | ConvertFrom-Json -Depth 40
    }
    function Get-TestCheck {
        param([string]$Name, [string]$Conclusion = 'FAILURE', [string]$Log = '', [switch]$Required, [string]$Workflow = 'CI', $RunId = 100, $JobId = 1, [string]$At = '2026-01-01T00:00:00Z')
        $excerpt = if ($Log) { & $script:Module { param($t) Get-PRDLogExcerpt -Text $t } $Log } else { $null }
        [pscustomobject]@{
            Name = $Name; Workflow = $Workflow; Event = 'pull_request'; App = 'github-actions'; Status = 'COMPLETED'; Conclusion = $Conclusion
            IsRequired = [bool]$Required; JobId = $JobId; RunId = $RunId; StartedAt = $At; CompletedAt = $At; Url = "https://example.test/job/$JobId"
            OutputTitle = ''; OutputSummary = ''; FailedStep = ''; Steps = @(); Log = $excerpt
        }
    }
    function Get-TestData {
        param([hashtable]$PullRequest = @{}, [hashtable]$Data = @{})
        $pr = @{
            number = 42; title = 'Test PR'; url = 'https://example.test/pr/42'; state = 'OPEN'; isDraft = $false
            mergeable = 'MERGEABLE'; mergeStateStatus = 'CLEAN'; reviewDecision = $null
            baseRefName = 'main'; baseRefOid = 'b' * 40; headRefName = 'feat/x'; headRefOid = 'a' * 40
            isCrossRepository = $false; authorAssociation = 'MEMBER'
            files = [pscustomobject]@{ nodes = @([pscustomobject]@{ path = 'src/app.ts'; changeType = 'MODIFIED' }) }
            commits = [pscustomobject]@{ nodes = @([pscustomobject]@{ commit = [pscustomobject]@{ oid = 'a' * 40; messageHeadline = 'feat: x'; committedDate = '2026-01-01T00:00:00Z'; signature = $null; parents = [pscustomobject]@{ totalCount = 1 } } }) }
            reviewRequests = [pscustomobject]@{ nodes = @() }; autoMergeRequest = $null; mergeQueueEntry = $null
        }
        foreach ($k in $PullRequest.Keys) { $pr[$k] = $PullRequest[$k] }
        $d = @{
            Repo = 'o/r'; Number = 42; HeadSha = 'a' * 40; CacheDirectory = ''; FromCache = $true
            PullRequest = [pscustomobject]$pr
            Repository = [pscustomobject]@{ squashMergeAllowed = $true; rebaseMergeAllowed = $true; mergeCommitAllowed = $true }
            Protection = $null; Rules = @(); Compare = [pscustomobject]@{ behind_by = 0; ahead_by = 1 }
            Checks = @(); ChecksTruncated = $false; WorkflowRuns = @(); WorkflowFiles = [pscustomobject]@{}; HiddenRuns = @()
            AllCheckRuns = @(); BaseCheckRuns = @()
            PlatformStatus = [pscustomobject]@{ indicator = 'none'; description = 'All Systems Operational'; incidents = @(); components = @() }
            UnresolvedThreads = @(); ChangesRequested = @()
        }
        foreach ($k in $Data.Keys) { $d[$k] = $Data[$k] }
        [pscustomobject]$d
    }
}

Describe 'Rule fixture: <Name>' -ForEach $ruleFixtures {
    It 'matches its recorded log snippet and produces a finding with that rule id' {
        $fixture = Get-Content $Path -Raw | ConvertFrom-Json
        $check = Get-TestCheck -Name $fixture.check -Log $fixture.log -Required
        # The recorded snippet is already trimmed: keep it whole as the excerpt.
        $check.Log = & $script:Module { param($t) Get-PRDLogExcerpt -Text $t -Cleaned -Context 60 } $fixture.log
        $d = Invoke-TestDiagnosis (Get-TestData -Data @{ Checks = @($check) }) -IncludeCascading
        $finding = $d.Findings | Where-Object RuleId -EQ $fixture.ruleId
        $finding | Should -Not -BeNullOrEmpty -Because "rule $($fixture.ruleId) should match the log recorded from $($fixture.source)"
        $finding.Checks | Should -Contain $fixture.check
        @($finding.FixSteps).Count | Should -BeGreaterThan 0
        $finding.Title | Should -Not -Match '\{\w+\}' -Because 'every placeholder in the title should be filled'
    }
}

Describe 'Rules without a harvested example' {
    It 'infra-network-transient: matches a network error on the anchor line and prescribes a rerun' {
        $check = Get-TestCheck -Name 'build' -Log "##[group]Run npm ci`n##[endgroup]`nnpm ERR! network request to https://registry.npmjs.org failed, reason: ECONNRESET`n##[error]Process completed with exit code 1."
        $f = (Invoke-TestDiagnosis (Get-TestData -Data @{ Checks = @($check) })).Findings | Where-Object RuleId -EQ 'infra-network-transient'
        $f.Flakiness | Should -Be 'ProbablyFlaky'
        $f.FixCommands | Should -Contain 'gh run rerun 100 --failed --repo o/r'
    }
    It 'infra-network-transient: does not match when the network word is only in test output above the real error' {
        $check = Get-TestCheck -Name 'unit' -Log "##[group]Run npm test`n##[endgroup]`n ok handles ECONNRESET from the upstream`n##[error]widget: the frobnicator is misaligned`n##[error]Process completed with exit code 1."
        (Invoke-TestDiagnosis (Get-TestData -Data @{ Checks = @($check) })).Findings.RuleId | Should -Not -Contain 'infra-network-transient'
    }
    It 'platform-fork-secrets-unavailable: only applies to a PR from a fork' {
        $log = "##[group]Run actions/deploy`n##[endgroup]`n##[error]Input required and not supplied: deploy-token`n"
        $fork = Invoke-TestDiagnosis (Get-TestData -PullRequest @{ isCrossRepository = $true } -Data @{ Checks = @(Get-TestCheck -Name 'deploy' -Log $log) })
        $same = Invoke-TestDiagnosis (Get-TestData -Data @{ Checks = @(Get-TestCheck -Name 'deploy' -Log $log) })
        $fork.Findings.RuleId | Should -Contain 'platform-fork-secrets-unavailable'
        $same.Findings.RuleId | Should -Not -Contain 'platform-fork-secrets-unavailable'
    }
    It 'gate-tier-declaration and gate-t1-approval-missing: one finding per failed gate condition, naming the reviewer roles' {
        ((Invoke-TestDiagnosis (Get-GoldenData '5766-3f3101dcc')).Findings | Where-Object RuleId -EQ 'gate-tier-declaration').Title | Should -Match 'must declare Tier: T2'
        $both = Get-TestCheck -Name 'merge-approval' -Required -Log "##[error]merge-approval: BLOCKED`n  B t1-approval: FAIL, no reviewer-App approval review at 3f3101dcc from a T1 reviewer role (Quality, Tech Lead, Security) other than the branch owner's`n  C tier-honesty: FAIL, R1: touches deploy/azure/Dockerfile.base, must declare Tier: T2 (declared no tier)`n"
        $found = (Invoke-TestDiagnosis (Get-TestData -Data @{ Checks = @($both) })).Findings
        $ids = $found.RuleId
        $approval = $found | Where-Object RuleId -EQ 'gate-t1-approval-missing'
        $approval.Title | Should -Match 'Quality, Tech Lead, Security'
        ($approval.FixSteps -join ' ') | Should -Match 'Ask one of these reviewer roles'
        $ids | Should -Contain 'gate-t1-approval-missing'
        $ids | Should -Contain 'gate-tier-declaration'
    }
    It 'gate-approval-missing-generic: used when the log does not name the roles' {
        $check = Get-TestCheck -Name 'merge-approval' -Required -Log "##[error]B approval: FAIL, no reviewer-App approval review seen at this head`n"
        (Invoke-TestDiagnosis (Get-TestData -Data @{ Checks = @($check) })).Findings.RuleId | Should -Contain 'gate-approval-missing-generic'
    }
    It 'dependabot-pnpm-transitive-security-update (seed): matches the Dependabot log and prescribes a scoped override' {
        $check = Get-TestCheck -Name 'Dependabot' -Log "##[error]Dependabot cannot update lodash to a non-vulnerable version`n"
        $data = Get-TestData -PullRequest @{ files = [pscustomobject]@{ nodes = @([pscustomobject]@{ path = 'app/pnpm-lock.yaml'; changeType = 'MODIFIED' }) } } -Data @{ Checks = @($check) }
        $f = (Invoke-TestDiagnosis $data).Findings | Where-Object RuleId -EQ 'dependabot-pnpm-transitive-security-update'
        ($f.FixSteps -join ' ') | Should -Match 'pnpm-workspace\.yaml'
    }
}

Describe 'Golden PR <File>' -ForEach $golden {
    It 'identifies the root cause that the actual fix addressed (<Fix>)' {
        $d = Invoke-TestDiagnosis (Get-GoldenData $File) -IncludeCascading
        $roots = @($d.Findings | Where-Object { $_.Cause -eq 'RootCause' -and $_.RuleId -like $RuleId })
        $hit = $roots | Where-Object { ($_.Checks -join ' ') -match $Check -and $_.Evidence -match $Evidence } | Select-Object -First 1
        $hit | Should -Not -BeNullOrEmpty -Because "a root-cause finding '$RuleId' on check /$Check/ with evidence /$Evidence/ was expected; got: $(($d.Findings | ForEach-Object { "$($_.Cause):$($_.RuleId)[$($_.Checks -join ',')]" }) -join '; ')"
        $hit.RuleId | Should -Not -Be 'unknown'
        if ($Flaky) { $hit.Flakiness | Should -Be 'ProbablyFlaky' }
    }
    It 'reports the ci-gate aggregator as Cascading, never as a root cause' {
        $d = Invoke-TestDiagnosis (Get-GoldenData $File) -IncludeCascading
        $gate = @($d.Findings | Where-Object { $_.Checks -contains 'ci-gate' })
        foreach ($g in $gate) { $g.Cause | Should -Be 'Cascading' }
        @((Invoke-TestDiagnosis (Get-GoldenData $File)).Findings | Where-Object Cause -EQ 'Cascading').Count | Should -Be 0 -Because 'cascading findings are hidden without -IncludeCascading'
    }
}

Describe 'Layer 1: platform' {
    It 'reports a GitHub incident with stalled runs first, and says not to push empty commits' {
        $data = Get-TestData -PullRequest @{ mergeStateStatus = 'BLOCKED' } -Data @{
            HiddenRuns = @([pscustomobject]@{ State = 'QueuedTooLong'; RunId = 7; Name = 'CI'; Event = 'pull_request'; Status = 'queued'; AgeMinutes = 40; Url = ''; Path = '.github/workflows/ci.yml' })
            PlatformStatus = [pscustomobject]@{ indicator = 'major'; description = 'Partial System Outage'; incidents = @([pscustomobject]@{ name = 'Actions delays'; status = 'investigating'; impact = 'major'; shortlink = '' }); components = @() }
        }
        $d = Invoke-TestDiagnosis $data
        $d.Findings[0].RuleId | Should -Be 'platform-github-outage-stalled-runs'
        $d.Findings[0].Layer | Should -Be 'Platform'
        ($d.Findings[0].FixSteps -join ' ') | Should -Match 'Do NOT push empty commits'
    }
    It 'reports queued runs as a runner problem when githubstatus shows no incident' {
        $data = Get-TestData -Data @{ HiddenRuns = @([pscustomobject]@{ State = 'QueuedTooLong'; RunId = 7; Name = 'CI'; Event = 'pull_request'; Status = 'queued'; AgeMinutes = 40; Url = ''; Path = '' }) }
        (Invoke-TestDiagnosis $data).Findings.RuleId | Should -Contain 'platform-runs-queued'
    }
    It 'reports startup_failure and fork approval, which the PR page hides' {
        $data = Get-TestData -PullRequest @{ isCrossRepository = $true; authorAssociation = 'FIRST_TIME_CONTRIBUTOR' } -Data @{ HiddenRuns = @(
                [pscustomobject]@{ State = 'StartupFailure'; RunId = 8; Name = 'Lint'; Event = 'pull_request'; Status = 'completed'; AgeMinutes = 5; Url = ''; Path = '.github/workflows/lint.yml' }
                [pscustomobject]@{ State = 'ActionRequired'; RunId = 9; Name = 'CI'; Event = 'pull_request'; Status = 'completed'; AgeMinutes = 5; Url = ''; Path = '.github/workflows/ci.yml' }) }
        $d = Invoke-TestDiagnosis $data
        $d.Findings.RuleId | Should -Contain 'platform-startup-failure'
        ($d.Findings | Where-Object RuleId -EQ 'platform-fork-approval-required').FixCommands | Should -Contain 'gh api -X POST repos/o/r/actions/runs/9/approve'
    }
}

Describe 'startup_failure: GitHub''s pull_request_target Actions-policy block (t/1062)' {
    BeforeAll {
        $script:PolicyFixture = Get-Content (Join-Path $PSScriptRoot 'fixtures' 'startup-policy' 'run-47022184572.json') -Raw | ConvertFrom-Json
        function Get-StartupRun {
            param([string]$Annotation, [string]$Status = 'Read', [switch]$NoAnnotationFields, [string]$EventName = 'pull_request_target')
            $run = [ordered]@{ State = 'StartupFailure'; RunId = 47022184572; Name = 'tier-check'; Event = $EventName; Status = 'completed'; AgeMinutes = 5; Url = ''; Path = '.github/workflows/tier-check.yml' }
            if (-not $NoAnnotationFields) { $run.Annotation = $Annotation; $run.AnnotationStatus = $Status }
            [pscustomobject]$run
        }
    }

    It 'the fixture is the quoted annotation of run 47022184572, marked as quoted because the API returns none' {
        $script:PolicyFixture.quoted | Should -BeTrue
        $script:PolicyFixture.run.id | Should -Be 47022184572
        $script:PolicyFixture.annotation | Should -Match 'restricts pull_request_target on public repositories by default'
    }
    It 'the policy annotation gives the new finding: it names the cause and the org-admin fix, and never says to edit the YAML' {
        $data = Get-TestData -Data @{ HiddenRuns = @(Get-StartupRun -Annotation $script:PolicyFixture.annotation) }
        $d = Invoke-TestDiagnosis $data
        $d.Findings.RuleId | Should -Contain 'platform-pull-request-target-policy'
        $d.Findings.RuleId | Should -Not -Contain 'platform-startup-failure'
        $f = $d.Findings | Where-Object RuleId -EQ 'platform-pull-request-target-policy'
        $f.Severity | Should -Be 'Blocking'
        $f.Title | Should -Match "pull_request_target policy"
        $f.Evidence | Should -Match 'restricts pull_request_target on public repositories'
        $f.Evidence | Should -Match 'The workflow file is not the problem'
        $steps = $f.FixSteps -join "`n"
        $steps | Should -Match 'organisation admin'
        $steps | Should -Match "Allow pull_request_target - r"
        $steps | Should -Not -Match '(?i)fix the workflow file|is invalid|edit the (workflow|yaml)|yaml syntax'
        ($f.FixCommands -join ' ') | Should -Not -Match 'rerun'
    }
    It 'the policy fix names the repository in the policy name (Allow pull_request_target - REPO)' {
        $data = Get-TestData -Data @{ Repo = 'AI-Rosetta-Stone/ai-triad-research'; HiddenRuns = @(Get-StartupRun -Annotation $script:PolicyFixture.annotation) }
        $f = (Invoke-TestDiagnosis $data).Findings | Where-Object RuleId -EQ 'platform-pull-request-target-policy'
        ($f.FixSteps -join "`n") | Should -Match "'Allow pull_request_target - ai-triad-research'"
    }
    It 'a non-policy startup_failure (an invalid workflow file) keeps the old rule and its YAML advice unchanged' {
        $data = Get-TestData -Data @{ HiddenRuns = @(Get-StartupRun -Annotation 'Invalid workflow file: .github/workflows/tier-check.yml#L249 - mapping values are not allowed here') }
        $d = Invoke-TestDiagnosis $data
        $d.Findings.RuleId | Should -Contain 'platform-startup-failure'
        $d.Findings.RuleId | Should -Not -Contain 'platform-pull-request-target-policy'
        ($d.Findings | Where-Object RuleId -EQ 'platform-startup-failure').FixSteps | Should -Contain 'Fix the workflow file and push.'
    }
    It 'an unreadable annotation on a pull_request_target run keeps the old rule and adds a FIRST step that says how to check, without naming the policy as the cause (Lead, t/1071)' {
        $data = Get-TestData -Data @{ Repo = 'AI-Rosetta-Stone/ai-triad-research'; HiddenRuns = @(Get-StartupRun -Annotation '' -Status 'Unavailable: GitHub returned no check run for check suite 1') }
        $d = Invoke-TestDiagnosis $data
        $d.Findings.RuleId | Should -Contain 'platform-startup-failure'
        $d.Findings.RuleId | Should -Not -Contain 'platform-pull-request-target-policy'
        $f = $d.Findings | Where-Object RuleId -EQ 'platform-startup-failure'
        $f.FixSteps[0] | Should -Match 'Read the red banner'
        $f.FixSteps[0] | Should -Match "If it says 'GitHub restricts pull_request_target on public repositories by default'"
        $f.FixSteps[0] | Should -Match "'Allow pull_request_target - ai-triad-research'"
        $f.FixSteps[0] | Should -Match 'do not edit the YAML'
        $f.FixSteps | Should -Contain 'Fix the workflow file and push.'
        $f.Title | Should -Not -Match 'policy'
        $f.Evidence | Should -Not -Match 'policy'
    }
    It 'an unreadable annotation on a pull_request run gets the old steps only (no check step)' {
        $data = Get-TestData -Data @{ HiddenRuns = @(Get-StartupRun -Annotation '' -Status 'Unavailable: GitHub returned no check run for check suite 1' -EventName 'pull_request') }
        $f = (Invoke-TestDiagnosis $data).Findings | Where-Object RuleId -EQ 'platform-startup-failure'
        $f.FixSteps.Count | Should -Be 3
        ($f.FixSteps -join "`n") | Should -Not -Match 'red banner|pull_request_target'
    }
    It 'a READ non-policy annotation, or an old cache record, on a pull_request_target run gets no check step either' {
        $read = Get-TestData -Data @{ HiddenRuns = @(Get-StartupRun -Annotation 'Invalid workflow file: x.yml#L1' -Status 'Read') }
        ((Invoke-TestDiagnosis $read).Findings | Where-Object RuleId -EQ 'platform-startup-failure').FixSteps.Count | Should -Be 3
        $old = Get-TestData -Data @{ HiddenRuns = @(Get-StartupRun -NoAnnotationFields) }
        ((Invoke-TestDiagnosis $old).Findings | Where-Object RuleId -EQ 'platform-startup-failure').FixSteps.Count | Should -Be 3
    }
    It 'a run record from an older cache (no Annotation field at all) keeps the old rule' {
        $data = Get-TestData -Data @{ HiddenRuns = @(Get-StartupRun -NoAnnotationFields) }
        (Invoke-TestDiagnosis $data).Findings.RuleId | Should -Contain 'platform-startup-failure'
    }

    Context 'collection: Get-PRDStartupAnnotation' {
        It 'reads the annotation text from the run''s check-suite check runs' {
            $r = & $script:Module {
                function Invoke-PRDApiPaged { param($Path, $Property, $MaxPages, $AllowStatus) , @([pscustomobject]@{ id = 9 }) }
                function Invoke-PRDApi { param($Path, $AllowStatus) , @([pscustomobject]@{ title = 'Startup failure'; message = 'GitHub restricts pull_request_target on public repositories by default.' }) }
                Get-PRDStartupAnnotation -Repo 'o/r' -Run ([pscustomobject]@{ id = 5; check_suite_id = 77 })
            }
            $r.Status | Should -Be 'Read'
            $r.Text | Should -Match 'restricts pull_request_target'
        }
        It 'WARNs and reports Unavailable when the check suite has no check run (what GitHub returned for run 47022184572)' {
            $r = & $script:Module {
                function Invoke-PRDApiPaged { param($Path, $Property, $MaxPages, $AllowStatus) , @() }
                Get-PRDStartupAnnotation -Repo 'o/r' -Run ([pscustomobject]@{ id = 5; check_suite_id = 77 }) -WarningVariable w -WarningAction SilentlyContinue
                $w
            }
            $r[0].Status | Should -Match '^Unavailable: GitHub returned no check run for check suite 77'
            "$($r[1])" | Should -Match 'could not read the annotation of startup_failure run 5'
        }
        It 'WARNs and reports Unavailable when the API call throws, and when the run has no check_suite_id' {
            $r = & $script:Module {
                function Invoke-PRDApiPaged { param($Path, $Property, $MaxPages, $AllowStatus) throw 'HTTP 502' }
                $a = Get-PRDStartupAnnotation -Repo 'o/r' -Run ([pscustomobject]@{ id = 5; check_suite_id = 77 }) -WarningVariable w1 -WarningAction SilentlyContinue
                $b = Get-PRDStartupAnnotation -Repo 'o/r' -Run ([pscustomobject]@{ id = 6 }) -WarningVariable w2 -WarningAction SilentlyContinue
                @($a, $b, $w1, $w2)
            }
            $r[0].Status | Should -Match 'Unavailable: .*HTTP 502'
            $r[1].Status | Should -Match 'no check_suite_id'
            "$($r[2])" | Should -Match 'falling back to the generic startup-failure advice'
            "$($r[3])" | Should -Match 'falling back to the generic startup-failure advice'
        }
    }
}

Describe 'Layer 2: merge state' {
    It 'DIRTY (real PR 5666): reports merge conflicts with real branch names in the commands' {
        $d = Invoke-TestDiagnosis (Get-GoldenData '5666-9007b73b6')
        $f = $d.Findings | Where-Object RuleId -EQ 'merge-state-dirty'
        $f.Severity | Should -Be 'Blocking'
        ($f.FixCommands -join "`n") | Should -Match 'git rebase origin/main'
        ($f.FixCommands -join "`n") | Should -Match 'feat/t723-anon-limits'
        $d.Mergeable | Should -BeFalse
    }
    It 'BEHIND: prescribes gh pr update-branch' {
        $d = Invoke-TestDiagnosis (Get-TestData -PullRequest @{ mergeStateStatus = 'BEHIND' } -Data @{ Compare = [pscustomobject]@{ behind_by = 4; ahead_by = 1 } })
        ($d.Findings | Where-Object RuleId -EQ 'merge-state-behind').FixCommands | Should -Contain 'gh pr update-branch 42 --repo o/r'
    }
    It 'DRAFT: prescribes gh pr ready' {
        $d = Invoke-TestDiagnosis (Get-TestData -PullRequest @{ isDraft = $true; mergeStateStatus = 'DRAFT' })
        ($d.Findings | Where-Object RuleId -EQ 'merge-state-draft').FixCommands | Should -Contain 'gh pr ready 42 --repo o/r'
    }
    It 'BLOCKED by a missing review: names the requested reviewer' {
        $requests = [pscustomobject]@{ nodes = @([pscustomobject]@{ asCodeOwner = $false; requestedReviewer = [pscustomobject]@{ __typename = 'User'; login = 'octocat' } }) }
        $d = Invoke-TestDiagnosis (Get-TestData -PullRequest @{ mergeStateStatus = 'BLOCKED'; reviewDecision = 'REVIEW_REQUIRED'; reviewRequests = $requests })
        ($d.Findings | Where-Object RuleId -EQ 'merge-blocked-review-required').Evidence | Should -Match 'octocat'
    }
    It 'BLOCKED by a code-owner review' {
        $rules = @([pscustomobject]@{ type = 'pull_request'; parameters = [pscustomobject]@{ require_code_owner_review = $true; required_approving_review_count = 1 } })
        $d = Invoke-TestDiagnosis (Get-TestData -PullRequest @{ mergeStateStatus = 'BLOCKED'; reviewDecision = 'REVIEW_REQUIRED' } -Data @{ Rules = $rules })
        $d.Findings.RuleId | Should -Contain 'merge-blocked-codeowner-review'
    }
    It 'BLOCKED by a required check that never reported' {
        $rules = @([pscustomobject]@{ type = 'required_status_checks'; parameters = [pscustomobject]@{ required_status_checks = @([pscustomobject]@{ context = 'build' }, [pscustomobject]@{ context = 'deploy-preview' }) } })
        $d = Invoke-TestDiagnosis (Get-TestData -PullRequest @{ mergeStateStatus = 'BLOCKED' } -Data @{ Rules = $rules; Checks = @(Get-TestCheck -Name 'build' -Conclusion 'SUCCESS' -Required) })
        ($d.Findings | Where-Object RuleId -EQ 'merge-blocked-required-check-missing').Title | Should -Match 'deploy-preview'
    }
    It 'BLOCKED by unsigned commits' {
        $rules = @([pscustomobject]@{ type = 'required_signatures' })
        $d = Invoke-TestDiagnosis (Get-TestData -PullRequest @{ mergeStateStatus = 'BLOCKED' } -Data @{ Rules = $rules })
        $d.Findings.RuleId | Should -Contain 'merge-blocked-unsigned-commits'
    }
    It 'BLOCKED with no visible cause: says so with low confidence instead of guessing' {
        $f = (Invoke-TestDiagnosis (Get-TestData -PullRequest @{ mergeStateStatus = 'BLOCKED' })).Findings | Where-Object RuleId -EQ 'merge-blocked-unknown'
        $f.Confidence | Should -Be 'Low'
    }
    It 'UNSTABLE: mergeable, with the non-required failure as a warning' {
        $d = Invoke-TestDiagnosis (Get-TestData -PullRequest @{ mergeStateStatus = 'UNSTABLE' } -Data @{ Checks = @(Get-TestCheck -Name 'optional-lint' -Log "##[error]lint: 3 problems`n") })
        $d.Mergeable | Should -BeTrue
        ($d.Findings | Where-Object RuleId -EQ 'merge-state-unstable').Severity | Should -Be 'Warning'
    }
    It 'CLEAN with green checks: ready to merge, no findings' {
        $d = Invoke-TestDiagnosis (Get-TestData -Data @{ Checks = @(Get-TestCheck -Name 'build' -Conclusion 'SUCCESS' -Required) })
        $d.Mergeable | Should -BeTrue
        @($d.Findings).Count | Should -Be 0
        $d.Summary | Should -Be 'Ready to merge.'
    }
}

Describe 'Layer 3: cascading from the workflow dependency graph' {
    It 'marks a job as Cascading when a job it needs also failed' {
        $yaml = "name: CI`non: pull_request`njobs:`n  build:`n    runs-on: ubuntu-latest`n  test:`n    needs: build`n    runs-on: ubuntu-latest`n  deploy:`n    needs: [test]`n    runs-on: ubuntu-latest`n"
        $data = Get-TestData -Data @{
            Checks = @(
                (Get-TestCheck -Name 'build' -JobId 1 -Log "##[error]src/a.ts(1,1): error TS2304: Cannot find name 'x'.`n" -At '2026-01-01T00:01:00Z')
                (Get-TestCheck -Name 'test' -JobId 2 -Log "##[error]no build output`n" -At '2026-01-01T00:02:00Z')
                (Get-TestCheck -Name 'deploy' -JobId 3 -Log "##[error]nothing to deploy`n" -At '2026-01-01T00:03:00Z'))
            WorkflowRuns = @([pscustomobject]@{ id = 100; name = 'CI'; path = '.github/workflows/ci.yml' })
            WorkflowFiles = [pscustomobject]@{ '.github/workflows/ci.yml' = $yaml }
        }
        $d = Invoke-TestDiagnosis $data -IncludeCascading
        ($d.Findings | Where-Object { $_.Checks -contains 'build' }).Cause | Should -Be 'RootCause'
        ($d.Findings | Where-Object { $_.Checks -contains 'test' }).Cause | Should -Be 'Cascading'
        ($d.Findings | Where-Object { $_.Checks -contains 'deploy' }).CascadesFrom | Should -Contain 'build'
        $d.CascadingCount | Should -Be 2
    }
}

Describe 'Layer 4: tool IDs' {
    It 'extracts a TypeScript error code and the file when no rule matches' {
        $check = Get-TestCheck -Name 'typecheck' -Log "##[group]Run npx tsc`n##[endgroup]`nsrc/app.ts(12,5): error TS2345: Argument of type 'string' is not assignable to parameter of type 'number'.`n##[error]Process completed with exit code 2."
        $f = (Invoke-TestDiagnosis (Get-TestData -Data @{ Checks = @($check) })).Findings | Select-Object -First 1
        $f.RuleId | Should -Be 'tool:TypeScript:TS2345'
        $f.Category | Should -Be 'Build'
        $f.Confidence | Should -Be 'Medium'
    }
    It 'links the PSScriptAnalyzer rule doc and offers the tool autofix' {
        $check = Get-TestCheck -Name 'lint-ps' -Log "##[group]Run Invoke-ScriptAnalyzer`n##[endgroup]`nPSAvoidUsingWriteHost Warning build.ps1 12 File uses Write-Host`n##[error]Process completed with exit code 1."
        $f = (Invoke-TestDiagnosis (Get-TestData -Data @{ Checks = @($check) })).Findings | Select-Object -First 1
        $f.DocUrl | Should -Be 'https://learn.microsoft.com/powershell/utility-modules/psscriptanalyzer/rules/AvoidUsingWriteHost'
        ($f.FixCommands -join ' ') | Should -Match 'Invoke-ScriptAnalyzer .* -Fix'
    }
    It 'names the failed Pester test' {
        $check = Get-TestCheck -Name 'pester' -Log "##[group]Run Invoke-Pester`n##[endgroup]`n  [-] adds two numbers 12ms (10ms|2ms)`n   Expected 3, but got 4.`n##[error]Process completed with exit code 1."
        (Invoke-TestDiagnosis (Get-TestData -Data @{ Checks = @($check) })).Findings[0].RuleId | Should -Be 'tool:Pester:adds two numbers'
    }
}

Describe 'Layer 5: flakiness' {
    It 'classifies a check that passed in another run on the same commit as ProbablyFlaky and prescribes a rerun first' {
        $check = Get-TestCheck -Name 'e2e' -JobId 5 -Log "##[error]browser crashed: target closed`n"
        $data = Get-TestData -Data @{ Checks = @($check); AllCheckRuns = @([pscustomobject]@{ id = 4; name = 'e2e'; status = 'completed'; conclusion = 'success' }, [pscustomobject]@{ id = 5; name = 'e2e'; status = 'completed'; conclusion = 'failure' }) }
        $f = (Invoke-TestDiagnosis $data).Findings[0]
        $f.Flakiness | Should -Be 'ProbablyFlaky'
        $f.FixCommands[0] | Should -Be 'gh run rerun 100 --failed --repo o/r'
        $f.FixCost | Should -Be 0
    }
    It 'does not call a deterministic gate flaky because it passed earlier on the same commit' {
        $check = Get-TestCheck -Name 'consult-hold-guard' -JobId 5 -Required -Log "##[error]consult-hold-guard: this PR carries the 'consult-hold' label`n"
        $data = Get-TestData -Data @{ Checks = @($check); AllCheckRuns = @([pscustomobject]@{ id = 4; name = 'consult-hold-guard'; status = 'completed'; conclusion = 'success' }) }
        (Invoke-TestDiagnosis $data).Findings[0].Flakiness | Should -BeNullOrEmpty
    }
}

Describe 'Layer 6: review' {
    It 'emits one actionable item per unresolved thread, with file:line, and one per changes-requested review' {
        $data = Get-TestData -PullRequest @{ mergeStateStatus = 'BLOCKED'; reviewDecision = 'CHANGES_REQUESTED' } -Data @{
            UnresolvedThreads = @(
                [pscustomobject]@{ Path = 'src/app.ts'; Line = 42; IsOutdated = $false; Author = 'alice'; Ask = 'Please handle the null case here.'; Url = 'https://example.test/t/1'; Replies = 0 }
                [pscustomobject]@{ Path = 'README.md'; Line = 3; IsOutdated = $true; Author = 'bob'; Ask = 'Typo.'; Url = 'https://example.test/t/2'; Replies = 1 })
            ChangesRequested = @([pscustomobject]@{ Author = 'alice'; SubmittedAt = '2026-01-01T00:00:00Z'; Ask = 'Two behaviours have no test.' })
        }
        $d = Invoke-TestDiagnosis $data
        $threads = @($d.Findings | Where-Object RuleId -EQ 'review-unresolved-thread')
        $threads.Count | Should -Be 2
        $threads[0].FixSteps[0] | Should -Match '^src/app\.ts:42 - Please handle the null case'
        $review = $d.Findings | Where-Object RuleId -EQ 'review-changes-requested'
        $review.Severity | Should -Be 'Blocking'
        $review.Title | Should -Be 'Changes requested by alice'
        $d.Findings.RuleId | Should -Not -Contain 'merge-blocked-unknown' -Because 'the review explains the block'
    }
}

Describe 'Layer 7: unknown failure on an unseen PR' {
    BeforeAll {
        $check = Get-TestCheck -Name 'frobnicate' -Required -Log "##[group]Run ./frobnicate.sh`n##[endgroup]`nstarting frobnicator v9`n##[error]the left-handed widget 7 refused to interlock`n##[error]Process completed with exit code 3."
        $script:Unknown = Invoke-TestDiagnosis (Get-TestData -PullRequest @{ mergeStateStatus = 'BLOCKED' } -Data @{ Checks = @($check) })
        $script:UnknownFinding = $script:Unknown.Findings | Where-Object { $_.Checks -contains 'frobnicate' }
    }
    It 'says Unknown' {
        $script:UnknownFinding.RuleId | Should -Be 'unknown'
        $script:UnknownFinding.Category | Should -Be 'Unknown'
        $script:UnknownFinding.Title | Should -Be "Unknown failure in 'frobnicate'"
    }
    It 'shows the evidence' {
        $script:UnknownFinding.Evidence | Should -Match 'the left-handed widget 7 refused to interlock'
    }
    It 'does not guess: low confidence, the hypothesis is labelled unverified and only quotes the log' {
        $script:UnknownFinding.Confidence | Should -Be 'Low'
        $script:UnknownFinding.Hypothesis | Should -Match '^Unverified: the first error line is ''the left-handed widget 7 refused to interlock'''
        ($script:UnknownFinding.FixSteps -join ' ') | Should -Match 'No rule in the rule pack matches'
        $script:UnknownFinding.Flakiness | Should -BeNullOrEmpty
    }
    It 'still gives a command to read the full log' {
        $script:UnknownFinding.FixCommands | Should -Contain 'gh run view 100 --repo o/r --job 1 --log-failed'
    }
}

Describe 'Ordering and output contract' {
    It 'orders blocking root causes first, then by how cheap the fix is (rerun before update branch before code change)' {
        $data = Get-TestData -PullRequest @{ mergeStateStatus = 'BEHIND'; reviewDecision = 'CHANGES_REQUESTED' } -Data @{
            Compare = [pscustomobject]@{ behind_by = 2; ahead_by = 1 }
            Checks = @(
                (Get-TestCheck -Name 'tier-check' -Required -JobId 1 -Log "##[error]tier-check CRASHED: Error: pulls.get: RATE-LIMITED, re-run after 23:12Z. GitHub API quota exhausted.`n")
                (Get-TestCheck -Name 'optional' -JobId 2 -Log "##[error]something odd`n"))
            ChangesRequested = @([pscustomobject]@{ Author = 'alice'; SubmittedAt = '2026-01-01T00:00:00Z'; Ask = 'Fix it.' })
        }
        $d = Invoke-TestDiagnosis $data
        $d.Findings[0].RuleId | Should -Be 'infra-github-api-rate-limit'
        $d.Findings[1].RuleId | Should -Be 'merge-state-behind'
        $d.Findings[2].RuleId | Should -Be 'review-changes-requested'
        $d.Findings[-1].Severity | Should -Be 'Warning'
    }
    It 'names every blocking issue in the summary, not only the first' {
        $d = Invoke-TestDiagnosis (Get-GoldenData '5666-9007b73b6')
        $d.Summary | Should -Match '^Blocked by 2 issues: \(1\) A consult hold is outstanding .*; \(2\) Merge conflicts with ''main'''
    }
    It 'gives a next step when nothing blocks but the PR cannot merge yet' {
        $running = Get-TestCheck -Name 'e2e' -Conclusion ''
        $running.Status = 'IN_PROGRESS'
        $d = Invoke-TestDiagnosis (Get-TestData -PullRequest @{ mergeStateStatus = 'BLOCKED' } -Data @{ Checks = @($running); Rules = @([pscustomobject]@{ type = 'merge_queue' }) })
        $d.Summary | Should -Match '^Not mergeable yet: \(1\) 1 check\(s\) are still running.*Next: '
    }
    It 'returns typed objects with the contract properties' {
        $d = Invoke-TestDiagnosis (Get-GoldenData '5731-e22b8dea2')
        $d.PSTypeNames[0] | Should -Be 'PRDoctor.Diagnosis'
        foreach ($p in 'Pr', 'Repo', 'HeadSha', 'Mergeable', 'Summary', 'Findings') { $d.PSObject.Properties[$p] | Should -Not -BeNullOrEmpty }
        $d.Mergeable | Should -BeOfType [bool]
        $f = $d.Findings[0]
        $f.PSTypeNames[0] | Should -Be 'PRDoctor.Finding'
        foreach ($p in 'Severity', 'Category', 'Layer', 'RuleId', 'Title', 'Evidence', 'Cause', 'Confidence', 'FixSteps', 'FixCommands', 'DocUrl') { $f.PSObject.Properties[$p] | Should -Not -BeNullOrEmpty }
        $f.Severity | Should -BeIn 'Blocking', 'Warning', 'Info'
        $f.Confidence | Should -BeIn 'High', 'Medium', 'Low'
        $f.Cause | Should -BeIn 'RootCause', 'Cascading'
    }
    It 'renders Markdown with a findings table and collapsible evidence' {
        $md = & $script:Module { param($d) ConvertTo-PRDMarkdown -Diagnosis $d } (Invoke-TestDiagnosis (Get-GoldenData '5731-e22b8dea2'))
        $md | Should -Match '## PR diagnosis: #5731'
        $md | Should -Match '\| # \| Severity \| Finding \|'
        $md | Should -Match '<details><summary>Evidence</summary>'
    }
}

Describe 'Get-PRDiagnosis command surface' {
    It 'takes Number from the pipeline by value and by property name' {
        $p = (Get-Command Get-PRDiagnosis).Parameters['Number'].Attributes | Where-Object { $_ -is [System.Management.Automation.ParameterAttribute] }
        $p.ValueFromPipeline | Should -BeTrue
        $p.ValueFromPipelineByPropertyName | Should -BeTrue
    }
    It 'supports -WhatIf and -Confirm for -PostComment' {
        (Get-Command Get-PRDiagnosis).Parameters.Keys | Should -Contain 'WhatIf'
        (Get-Command Get-PRDiagnosis).Parameters.Keys | Should -Contain 'Confirm'
    }
    It 'rejects a bad -Repo with an example of a good one' {
        { Get-PRDiagnosis -Number 1 -Repo 'https://github.com/AI-Rosetta-Stone' } | Should -Throw -ExpectedMessage '*for example AI-Rosetta-Stone/ai-triad-research*'
    }
    It 'does not require -Number, so it can diagnose a pull request list' {
        $p = (Get-Command Get-PRDiagnosis).Parameters['Number'].Attributes | Where-Object { $_ -is [System.Management.Automation.ParameterAttribute] }
        $p.Mandatory | Should -BeFalse
    }
    It 'uses the configured pull request list when no numbers and no -Repo are given' {
        $env:PRDOCTOR_PULLS_URL = $null
        $s = & $script:Module { Resolve-PRDPullsSource }
        $s.Repo | Should -Be 'AI-Rosetta-Stone/ai-triad-research'
        $s.Query | Should -BeNullOrEmpty
    }
    It 'lists the open pull requests of -Repo when it is given without numbers' {
        (& $script:Module { Resolve-PRDPullsSource -Repo 'https://github.com/contoso/app' }).Repo | Should -Be 'contoso/app'
    }
    It 'parses a pull request list URL and its search' {
        $s = & $script:Module { ConvertFrom-PRDPullsUrl -Value 'https://github.com/contoso/app/pulls?q=is%3Apr+is%3Aopen+label%3Abug' }
        $s.Repo | Should -Be 'contoso/app'
        $s.Query | Should -Be 'is:pr is:open label:bug'
        (& $script:Module { ConvertFrom-PRDPullsUrl -Value 'https://github.com/contoso/app/pulls' }).Query | Should -BeNullOrEmpty
    }
    It 'accepts a pull request list URL in -Url' {
        { Get-PRDiagnosis -Url 'https://github.com/contoso/app/pullsx' } | Should -Throw
        $p = (Get-Command Get-PRDiagnosis).Parameters['Url'].Attributes | Where-Object { $_ -is [ValidatePattern] }
        'https://github.com/contoso/app/pulls' | Should -Match $p.RegexPattern
        'https://github.com/contoso/app/pulls?q=is:open' | Should -Match $p.RegexPattern
    }
    It 'lists open pull requests through the pulls endpoint, and a search through the search API' {
        $paths = & $script:Module {
            $script:seen = @()
            Mock Invoke-PRDApiPaged { $script:seen += $Path; [pscustomobject]@{ number = 7 } }
            Get-PRDPullRequestNumberList -Repo 'contoso/app' | Out-Null
            Get-PRDPullRequestNumberList -Repo 'contoso/app' -Query 'is:open label:bug' | Out-Null
            $script:seen
        }
        $paths[0] | Should -Be 'repos/contoso/app/pulls?state=open'
        [uri]::UnescapeDataString($paths[1]) | Should -Be 'search/issues?q=repo:contoso/app is:pr is:open label:bug'
    }
    It 'uses the configured default repository when -Repo is omitted' {
        & $script:Module { Resolve-PRDRepo } | Should -Be 'AI-Rosetta-Stone/ai-triad-research'
    }
    It 'has comment-based help with examples for every public command' {
        foreach ($name in 'Get-PRDiagnosis', 'Update-PRFixKnowledge', 'Test-PRDoctorRules') {
            $help = Get-Help $name -Full
            $help.Synopsis | Should -Not -BeNullOrEmpty
            @($help.examples.example).Count | Should -BeGreaterThan 1
        }
    }
}

Describe 'Test-PRDoctorRules' {
    It 'replays every harvested example with no change from the accepted baseline' {
        @(Test-PRDoctorRules -Mismatch).Count | Should -Be 0
    }
    It 'reports precision and recall per rule' {
        $r = Test-PRDoctorRules -RuleId 'infra-github-api-rate-limit'
        $r.Examples | Should -BeGreaterThan 100
        $r.Precision | Should -Be 1
        $r.Recall | Should -Be 1
    }
    It 'catches a rule edit that breaks prior diagnoses' {
        $temp = Join-Path ([System.IO.Path]::GetTempPath()) "prd-rules-$([guid]::NewGuid().ToString('N'))"
        Copy-Item (Join-Path $PSScriptRoot '..' 'rules') $temp -Recurse
        try {
            $file = Join-Path $temp '50-curated.json'
            $edited = Get-Content $file -Raw | ConvertFrom-Json
            ($edited | Where-Object id -EQ 'infra-github-api-rate-limit').match.logRegex = 'NEVER-MATCHES-ANYTHING'
            $edited | ConvertTo-Json -Depth 8 | Set-Content $file
            @(Test-PRDoctorRules -RulePath $temp -Mismatch).Count | Should -BeGreaterThan 50
            (Test-PRDoctorRules -RulePath $temp -RuleId 'infra-github-api-rate-limit').Recall | Should -BeLessThan 1
        }
        finally { Remove-Item $temp -Recurse -Force }
    }
}
