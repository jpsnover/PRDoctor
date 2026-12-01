#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'PRDoctor.psd1') -Force
}

Describe 'Get-PRDLogExcerpt' {
    It 'ignores the echoed script of a Run group and anchors on the real error line' {
        InModuleScope PRDoctor {
            $log = @(
                '2026-12-01T04:43:27.4934015Z some earlier output'
                '2026-12-01T04:43:27.6629415Z ##[group]Run echo "::error::gate: a job did not pass"'
                '2026-12-01T04:43:27.6631215Z echo "::error::gate: a job did not pass"'
                '2026-12-01T04:43:27.6632576Z exit 1'
                '2026-12-01T04:43:27.6669156Z ##[endgroup]'
                '2026-12-01T04:43:27.6754307Z ##[error]gate: a job did not pass'
                '2026-12-01T04:43:27.6764331Z ##[error]Process completed with exit code 1.'
                '2026-12-01T04:43:28.0000000Z Post job cleanup.'
            ) -join "`n"
            $x = Get-PRDLogExcerpt -Text $log
            $x.AnchorKind | Should -Be 'Strong'
            $x.Anchor | Should -Be '##[error]gate: a job did not pass'
            $x.Signature | Should -Be 'gate: a job did not pass'
            $x.Excerpt | Should -Not -Match 'exit 1\b'
            $x.Excerpt | Should -Not -Match '^\d{4}-\d\d-\d\dT'
        }
    }

    It 'strips ANSI colour codes' {
        InModuleScope PRDoctor {
            $esc = [char]27
            $x = Get-PRDLogExcerpt -Text "2026-12-01T00:00:00.0000000Z ${esc}[31mError: boom${esc}[0m`n2026-12-01T00:00:01.0000000Z ##[error]Process completed with exit code 1."
            $x.Anchor | Should -Be 'Error: boom'
        }
    }

    It 'uses the last output line as the signature when only an exit code is reported' {
        InModuleScope PRDoctor {
            $log = "##[group]Run ./check.sh`n##[endgroup]`ncheck: 3 files out of date`n##[error]Process completed with exit code 2."
            $x = Get-PRDLogExcerpt -Text $log
            $x.AnchorKind | Should -Be 'Weak'
            $x.Signature | Should -Be 'check: <n> files out of date [Process completed with exit code <n>.]'
        }
    }

    It 'finds the first error inside the failed step, not in an earlier passing step' {
        InModuleScope PRDoctor {
            $log = @(
                '##[group]Run step-one'
                '##[endgroup]'
                'Error: this text is in a step that passed'
                '##[group]Run step-two'
                '##[endgroup]'
                'src/a.ts(4,2): error TS2345: Argument of type string is not assignable'
                '##[error]Process completed with exit code 1.'
            ) -join "`n"
            (Get-PRDLogExcerpt -Text $log).Anchor | Should -Match 'TS2345'
        }
    }

    It 'returns an empty excerpt for an empty log' {
        InModuleScope PRDoctor { (Get-PRDLogExcerpt -Text '').AnchorKind | Should -Be 'None' }
    }
}

Describe 'Get-PRDLogSignature and ConvertTo-PRDLogRegex' {
    It 'replaces numbers, hashes and durations' {
        InModuleScope PRDoctor {
            Get-PRDLogSignature -Line '##[error]Test 12 failed after 3.5s at 0a1b2c3d4e5f' | Should -Be 'Test <n> failed after <dur> at <sha>'
        }
    }

    It 'produces a regex that matches the original line and its variants' {
        InModuleScope PRDoctor {
            $line = 'Tests Passed: 120, Failed: 3, Skipped: 0 in commit 0a1b2c3d4e5f'
            $regex = ConvertTo-PRDLogRegex -Signature (Get-PRDLogSignature -Line $line)
            $line | Should -Match $regex
            'Tests Passed: 7, Failed: 19, Skipped: 2 in commit ffffffffffff' | Should -Match $regex
            'Tests Passed: all' | Should -Not -Match $regex
        }
    }
}

Describe 'Find-PRDTransition' {
    BeforeAll {
        function Get-TestCheck {
            param($Name, $Conclusion, $At, $Job = 1, $Run = 1)
            [pscustomobject]@{
                __typename = 'CheckRun'; name = $Name; conclusion = $Conclusion; databaseId = $Job
                startedAt = $At; completedAt = $At
                checkSuite = [pscustomobject]@{ app = [pscustomobject]@{ slug = 'github-actions' }; workflowRun = [pscustomobject]@{ databaseId = $Run; event = 'pull_request'; workflow = [pscustomobject]@{ name = 'CI' } } }
            }
        }
        function Get-TestCommit {
            param($Oid, $Message, [object[]]$Check)
            $rollup = if ($Check) { [pscustomobject]@{ state = 'X'; contexts = [pscustomobject]@{ totalCount = $Check.Count; nodes = $Check } } } else { $null }
            [pscustomobject]@{ commit = [pscustomobject]@{ oid = $Oid; messageHeadline = $Message; committedDate = '2026-01-01T00:00:00Z'; parents = [pscustomobject]@{ totalCount = 1 }; statusCheckRollup = $rollup } }
        }
        function Get-TestPr {
            param([object[]]$Commit, $State = 'MERGED')
            [pscustomobject]@{ number = 7; url = 'https://example.test/pr/7'; state = $State; title = 'test'; commits = [pscustomobject]@{ totalCount = $Commit.Count; nodes = $Commit } }
        }
    }

    It 'reports a CodeFix with the commits between the red and the green SHA' {
        $pr = Get-TestPr -Commit @(
            (Get-TestCommit 'aaa' 'feat: add' @((Get-TestCheck 'lint' 'FAILURE' '2026-01-01T00:00:00Z' 11), (Get-TestCheck 'test' 'SUCCESS' '2026-01-01T00:00:00Z' 12)))
            (Get-TestCommit 'bbb' 'wip (no checks ran)' $null)
            (Get-TestCommit 'ccc' 'fix: lint' @((Get-TestCheck 'lint' 'SUCCESS' '2026-01-01T01:00:00Z' 13)))
        )
        $t = @(InModuleScope PRDoctor -Parameters @{ pr = $pr } { Find-PRDTransition -PullRequest $pr -Repo 'o/r' })
        $t.Count | Should -Be 1
        $t[0].Kind | Should -Be 'CodeFix'
        $t[0].Identity | Should -Be 'CI/lint'
        $t[0].RedSha | Should -Be 'aaa'
        $t[0].GreenSha | Should -Be 'ccc'
        $t[0].JobId | Should -Be 11
        @($t[0].FixCommits).Sha | Should -Be @('bbb', 'ccc')
    }

    It 'reports a Retrigger when a check fails and then passes on the same SHA' {
        $pr = Get-TestPr -Commit @(
            (Get-TestCommit 'aaa' 'feat' @((Get-TestCheck 'guard' 'FAILURE' '2026-01-01T00:00:00Z' 21 1), (Get-TestCheck 'guard' 'SUCCESS' '2026-01-01T00:10:00Z' 22 2)))
        )
        $t = @(InModuleScope PRDoctor -Parameters @{ pr = $pr } { Find-PRDTransition -PullRequest $pr -Repo 'o/r' })
        $t.Count | Should -Be 1
        $t[0].Kind | Should -Be 'Retrigger'
        $t[0].JobId | Should -Be 21
    }

    It 'reports Unrecovered, counts the red streak and lists co-failures' {
        $pr = Get-TestPr -State 'CLOSED' -Commit @(
            (Get-TestCommit 'aaa' 'one' @((Get-TestCheck 'test' 'FAILURE' '2026-01-01T00:00:00Z' 31)))
            (Get-TestCommit 'bbb' 'two' @((Get-TestCheck 'test' 'FAILURE' '2026-01-01T01:00:00Z' 32), (Get-TestCheck 'gate' 'FAILURE' '2026-01-01T01:00:00Z' 33)))
        )
        $t = @(InModuleScope PRDoctor -Parameters @{ pr = $pr } { Find-PRDTransition -PullRequest $pr -Repo 'o/r' })
        $test = $t | Where-Object Check -EQ 'test'
        $test.Kind | Should -Be 'Unrecovered'
        $test.RedStreak | Should -Be 2
        $test.RedSha | Should -Be 'bbb'
        $test.CoFailures | Should -Be @('CI/gate')
    }

    It 'does not treat cancelled or skipped runs as failures' {
        $pr = Get-TestPr -Commit @(
            (Get-TestCommit 'aaa' 'one' @((Get-TestCheck 'test' 'CANCELLED' '2026-01-01T00:00:00Z'), (Get-TestCheck 'e2e' 'SKIPPED' '2026-01-01T00:00:00Z')))
        )
        @(InModuleScope PRDoctor -Parameters @{ pr = $pr } { Find-PRDTransition -PullRequest $pr -Repo 'o/r' }).Count | Should -Be 0
    }
}

Describe 'ConvertTo-PRDCheckKey' {
    It 'folds shard numbers' {
        InModuleScope PRDoctor { ConvertTo-PRDCheckKey -Identity 'CI/test-powershell (3)' | Should -Be 'CI/test-powershell (n)' }
    }
    It 'keeps named matrix legs apart' {
        InModuleScope PRDoctor { ConvertTo-PRDCheckKey -Identity 'CI/test-electron (poviewer)' | Should -Be 'CI/test-electron (poviewer)' }
    }
}

Describe 'Merge-PRDHarvestedRule' {
    It 'adds new rules, refreshes unreviewed rules and keeps the text of reviewed rules' {
        InModuleScope PRDoctor {
            $existing = @(
                [pscustomobject]@{ id = 'h-a'; diagnosis = 'hand-written'; fix = @('do x'); hits = 1; examples = @(); stats = $null; flakyLikelihood = 0; reviewed = $true }
                [pscustomobject]@{ id = 'h-b'; diagnosis = 'old draft'; fix = @(); hits = 1; examples = @(); stats = $null; flakyLikelihood = 0; reviewed = $false }
            )
            $fresh = @(
                [ordered]@{ id = 'h-a'; diagnosis = 'new draft a'; fix = @('auto'); hits = 9; examples = @('o/r#1'); stats = @{ codeFix = 9 }; flakyLikelihood = 0.5; reviewed = $false }
                [ordered]@{ id = 'h-b'; diagnosis = 'new draft b'; fix = @('auto'); hits = 4; examples = @(); stats = @{}; flakyLikelihood = 0; reviewed = $false }
                [ordered]@{ id = 'h-c'; diagnosis = 'brand new'; fix = @('auto'); hits = 2; examples = @(); stats = @{}; flakyLikelihood = 0; reviewed = $false }
            )
            $m = Merge-PRDHarvestedRule -Existing $existing -Fresh $fresh
            $m.Added | Should -Be 1
            $m.Updated | Should -Be 2
            $a = $m.Rules | Where-Object id -EQ 'h-a'
            $a.diagnosis | Should -Be 'hand-written'
            $a.hits | Should -Be 9
            $a.flakyLikelihood | Should -Be 0.5
            ($m.Rules | Where-Object id -EQ 'h-b').diagnosis | Should -Be 'new draft b'
            ($m.Rules | Where-Object id -EQ 'h-c').diagnosis | Should -Be 'brand new'
        }
    }
}

Describe 'Seed rule pack' {
    It 'is valid JSON with the required fields on every rule' {
        $rules = Get-Content (Join-Path $PSScriptRoot '..' 'rules' '00-seed.json') -Raw | ConvertFrom-Json
        $rules.Count | Should -BeGreaterOrEqual 3
        foreach ($rule in $rules) {
            foreach ($field in 'id', 'category', 'layer', 'match', 'diagnosis', 'fix', 'source') {
                $rule.PSObject.Properties[$field] | Should -Not -BeNullOrEmpty -Because "$($rule.id) needs '$field'"
            }
            $rule.source | Should -Be 'seed'
        }
    }
}
