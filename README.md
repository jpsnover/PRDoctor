# PRDoctor

PRDoctor is a PowerShell module that tells you why a GitHub pull request cannot merge, which problem is the root cause, and what to do about it.

```powershell
PS> Get-PRDiagnosis 5666

    Pr Mergeable Block Warn Summary
    -- --------- ----- ---- -------
  5666 False         2    0 Blocked by 2 issues: (1) A consult hold is outstanding (label 'consult-hold');
                            (2) Merge conflicts with 'main'
```

It is read-only. It never pushes, reruns or changes anything; it gives you the commands and leaves the decision to you.

The diagnosis knowledge is data, not code. Rules live in JSON files under `rules/`, and `Update-PRFixKnowledge` grows them from your own PR history.

## Requirements

- PowerShell 7.4 or later
- The [GitHub CLI](https://cli.github.com) (`gh`), authenticated with `gh auth login` (scopes `repo` and `workflow`)
- Pester 5 and PSScriptAnalyzer, only to run the tests

## Install

```powershell
git clone https://github.com/jpsnover/PRDoctor.git
Import-Module ./PRDoctor/PRDoctor.psd1
```

## Diagnose a pull request

```powershell
# One PR in the default repository
Get-PRDiagnosis 5766

# Another repository, or a URL
Get-PRDiagnosis 12 -Repo contoso/app
Get-PRDiagnosis -Url https://github.com/contoso/app/pull/12

# Every open PR, keeping the ones that cannot merge
Get-PRDiagnosis | Where-Object { -not $_.Mergeable }

# Every PR of a list URL, with or without a search
Get-PRDiagnosis -Url https://github.com/contoso/app/pulls
Get-PRDiagnosis -Url 'https://github.com/contoso/app/pulls?q=is:pr+is:open+label:bug'
```

With no PR numbers, `Get-PRDiagnosis` diagnoses every PR of a list: the open PRs of `-Repo` if you give it; otherwise the list at `$env:PRDOCTOR_PULLS_URL`, then at `defaultPullsUrl` in `config.json` (https://github.com/AI-Rosetta-Stone/ai-triad-research/pulls), then the open PRs of the default repository. With `-FromCache`, it diagnoses the PRs that have a cache entry.

The default view is one line per PR. The summary names every issue that must be fixed. To see the evidence, fix steps and commands:

```powershell
Get-PRDiagnosis 5766 | Format-List          # the whole diagnosis
(Get-PRDiagnosis 5766).Findings | Format-List   # one finding at a time
```

| Switch | What it does |
|---|---|
| `-FromCache` | Diagnoses from the responses cached by an earlier run. Makes no API calls. |
| `-IncludeCascading` | Shows the failures that only follow from a root cause. They are hidden by default. |
| `-AsMarkdown` | Emits a Markdown report instead of objects. |
| `-PostComment` | Posts that report as a PR comment. Supports `-WhatIf` and `-Confirm`. This is the only thing the module can write to GitHub. |
| `-UseLLM` | For findings with an unknown cause, sends only the trimmed log excerpt and the list of changed files to Claude and adds its answer, labelled as an unverified hypothesis. Needs `ANTHROPIC_API_KEY`. |
| `-AtSha <sha>` | Diagnoses the checks of an earlier commit of the PR instead of its head. |

### The default repository

When you omit `-Repo`, PRDoctor uses the first of these that is set:

1. the `PRDOCTOR_REPO` environment variable
2. `defaultRepo` in `config.json` (shipped as `AI-Rosetta-Stone/ai-triad-research`)
3. the `origin` remote of the current git repository

Edit `config.json` to point it at your own repository.

## What comes back

One `PRDoctor.Diagnosis` per PR: `Pr`, `Repo`, `HeadSha`, `Mergeable`, `Summary` and `Findings`.

Each `PRDoctor.Finding` has:

| Property | Meaning |
|---|---|
| `Severity` | `Blocking`, `Warning` or `Info` |
| `Cause` | `RootCause` or `Cascading` |
| `Confidence` | `High`, `Medium` or `Low` |
| `Category`, `Layer`, `RuleId` | Where the finding came from |
| `Title`, `Evidence` | What is wrong, and the log excerpt or API fact behind it |
| `FixSteps` | Ordered steps for a person |
| `FixCommands` | Copy-pasteable `gh`, `git` or tool commands with the PR's real branch names |
| `Flakiness` | `ProbablyFlaky` when a rerun should come first |
| `DocUrl` | The official doc for the rule, when there is one |

Findings are ordered with blocking root causes first, then by how cheap the fix is: a rerun before an update of the branch before a code change.

## How it decides

PRDoctor collects the PR in one pass (one GraphQL query plus a few REST calls), then evaluates it in layers:

1. **Platform** - a GitHub incident, stalled or queued runs, `startup_failure`, runs waiting for fork approval.
2. **Merge state** - conflicts, behind base, draft, and exactly which rule blocks the merge: a missing review, a code-owner review, unresolved conversations, a required check that is missing or still running, unsigned commits, linear history, the merge queue.
3. **Failed checks** - each failed check's log is trimmed to the error region and matched against the rule pack. The workflow's `needs:` graph tells the first failure from the ones that follow it; those are marked `Cascading`.
4. **Tool IDs** - PSScriptAnalyzer and ESLint rule names, TypeScript, C# and NuGet error codes, CodeQL query IDs, and Pester, Vitest and pytest test names, with the tool's own doc and autofix command.
5. **Flakiness** - a check that passed in another run on the same commit, or that matches a pattern a rerun has fixed before, is `ProbablyFlaky`.
6. **Review** - one item per changes-requested review and unresolved thread, with `file:line`.
7. **Unknown** - when nothing matches, the finding says so, shows the excerpt, and gives the first error line as a low-confidence hypothesis. It does not invent a cause.

## The rule pack

Every `rules/*.json` file is loaded in name order. A later rule with the same `id` replaces an earlier one.

| File | Contents |
|---|---|
| `rules/00-seed.json` | Rules from known incidents: GitHub outages, Dependabot and pnpm transitive updates, CI fan-out without `cancel-in-progress`. |
| `rules/50-curated.json` | Hand-written rules. These win over harvested ones. |
| `rules/harvested.json` | Draft rules generated by `Update-PRFixKnowledge`. |
| `rules/tools/tool-ids.json` | The patterns for tool-native IDs. |

A rule looks like this:

```json
{
  "id": "dotnet-restore-nu1101",
  "category": "Dependency",
  "layer": "CheckFailure",
  "match": { "checkName": "^build$", "logRegex": "error NU1101: Unable to find package (?<pkg>\\S+)", "files": "**/*.csproj" },
  "diagnosis": "Package {pkg} was not found on the configured feeds.",
  "fix": [ "Check the package name and version.", "List the feeds the build uses." ],
  "fixCommands": [ "dotnet nuget list source" ],
  "docUrl": "https://learn.microsoft.com/nuget/reference/errors-and-warnings/nu1101",
  "flakyLikelihood": 0.0,
  "source": "manual"
}
```

Capture groups (`{1}`, `{pkg}`) and context values (`{repo}`, `{pr}`, `{headRef}`, `{baseRef}`, `{check}`, `{runId}`, `{jobId}`, `{sha}`) are filled into the text.

Optional fields:

- `priority` - a higher number wins when several rules match.
- `role: "Aggregate"` - the check only summarises other jobs, so it is `Cascading` whenever another check failed.
- `additive: true` - report this rule as well as the winning one, for a gate that lists several failed conditions.
- `match.scope: "anchor"` - match the error line only, not the whole excerpt. Use it for words that also appear in test output.
- `fixCost` - 0 rerun or wait, 1 update the branch, 2 an action by a person, 3 a code change.

## Learn from your PR history

```powershell
Update-PRFixKnowledge -Repo contoso/app -Count 500
```

This reads the most recent merged and closed PRs and finds every check that went from red to green: fixed by a later commit, green on the same commit in a new run, or fixed by a plain rerun. It clusters them into failure patterns and writes:

- `rules/harvested.json` - one draft rule per pattern
- `reports/history.md` - the top patterns, with links to example PRs and the clusters that need a person to decide
- `data/harvest-examples.json` - the real examples behind each rule

Running it again adds new rules and refreshes the numbers of existing ones. A harvested rule that you edit and mark `"reviewed": true` keeps your text.

Harvested rules are drafts. Review them before you rely on them.

## Check that a rule edit broke nothing

```powershell
Test-PRDoctorRules | Where-Object { $_.Precision -lt 1 -or $_.Recall -lt 1 }
Test-PRDoctorRules -Mismatch | Format-Table Example, Check, Expected, Actual
```

`Test-PRDoctorRules` replays every harvested example through the rule pack and reports precision and recall per rule against the accepted baseline in `data/replay-baseline.json`. When a change is intended, accept it with `Test-PRDoctorRules -UpdateBaseline`.

## Cache

Raw API responses are cached under `$env:TEMP/PRDoctor/<owner>__<repo>/<pr>/<sha>/`, so a rerun is fast and the evidence can be inspected. Set `PRDOCTOR_CACHE` to use another folder.

## Tests

```powershell
Invoke-Pester ./tests
Invoke-ScriptAnalyzer -Path . -Recurse
```

The suite runs offline. It includes one fixture per curated rule and ten recorded historical PRs for which the diagnosis must name the failure that the real fix addressed.

To record another PR as a fixture:

```powershell
./tests/tools/Save-GoldenFixture.ps1 -Repo contoso/app -Number 123 -AtSha 0a1b2c3d4e
```

## Limits

- GitHub's API does not list conflicting files. PRDoctor lists them only when you run it from a clone that has both commits; otherwise the finding gives the command that lists them.
- GitHub keeps no history of merge state, so `-AtSha` shows the checks of an earlier commit with the current merge state.
- A rule that the token cannot read (some organisation rulesets, deployment protection) is reported as a block of unknown cause, with low confidence.
- The curated and harvested rules in this repository come from one repository's history. Run `Update-PRFixKnowledge` on your own.
