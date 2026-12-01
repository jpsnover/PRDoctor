# PR history: failure patterns and the fixes that worked

Generated 2026-12-01 12:58 UTC by `Update-PRFixKnowledge`. Draft rules are in `rules/harvested.json`.

## Scope

| Repo | PRs | Merged | Closed unmerged | Red checks found | Fixed by code | Green on same commit, new run | Fixed by plain rerun | Never recovered |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| AI-Rosetta-Stone/ai-triad-research | 500 | 422 | 78 | 1233 | 525 | 340 | 189 | 179 |

Log evidence was collected for 685 of 1233 red checks. The rest had expired logs or were over the per-check sample cap; they are counted under `<no-evidence>`.

How to read the columns:

- **Code** - the check failed on one head commit and passed on a later one. The fix is the diff between them.
- **Re-trigger** - the check failed and later passed on the same commit in a new run. No code changed; something else did (an approval, a label, a comment, a manual re-run of the whole workflow).
- **Rerun** - attempt 1 of the workflow run failed and a later attempt of the same run passed. This is the flaky signal.
- **Unrecovered** - the check was still red on the last commit that reported it.

## Top 25 patterns by frequency

| # | Hits | PRs | Check | Signature | Code | Re-trigger | Rerun | Unrecovered | Flaky | Review? |
|---:|---:|---:|---|---|---:|---:|---:|---:|---:|---|
| [1](#pattern-1) | 205 | 142 | `evaluate` | <no-evidence> | 54 | 103 | 32 | 16 | 17% | **yes** |
| [2](#pattern-2) | 162 | 129 | `ci-gate` | <no-evidence> | 132 | 7 | 9 | 14 | 6% | **yes** |
| [3](#pattern-3) | 126 | 89 | `consult-hold-guard` | <no-evidence> | 38 | 77 | 7 | 4 | 6% | **yes** |
| [4](#pattern-4) | 99 | 77 | `t1-approval-guard` | t<n>-approval-guard: FAILING | 31 | 0 | 7 | 61 | 18% | **yes** |
| [5](#pattern-5) | 40 | 38 | `merge-approval` | <no-evidence> | 23 | 0 | 0 | 17 | 0% | **yes** |
| [6](#pattern-6) | 40 | 29 | `consult-hold-guard` | consult-hold-guard: this PR carries the 'consult-hold' label — a mandatory consult/review ... | 11 | 28 | 1 | 0 | 2% | **yes** |
| [7](#pattern-7) | 40 | 35 | `ci-gate` | ci-gate: a gated job did not pass (see results above) | 24 | 13 | 2 | 1 | 5% | **yes** |
| [8](#pattern-8) | 39 | 29 | `tier-check` | tier-check CRASHED: Error: pulls.get: RATE-LIMITED, re-run after <n>:<n>Z. GitHub API quot... | 9 | 11 | 16 | 3 | 44% | **yes** |
| [9](#pattern-9) | 34 | 27 | `cl-path-check` | cl-path-check CRASHED: Error: pulls.get: RATE-LIMITED, re-run after <n>:<n>Z. GitHub API q... | 11 | 5 | 14 | 4 | 47% | **yes** |
| [10](#pattern-10) | 28 | 21 | `evaluate` | t<n>-approval-guard CRASHED: Error: pulls.get: RATE-LIMITED, re-run after <n>:<n>Z. GitHub... | 7 | 10 | 11 | 0 | 39% | **yes** |
| [11](#pattern-11) | 26 | 20 | `Record base ref (t/3687)` | record-base-ref: rate limited and the reset is <dur> away, past the <dur> cap. Last error:... | 3 | 10 | 13 | 0 | 50% | **yes** |
| [12](#pattern-12) | 18 | 13 | `joint-gv-guard` | joint-gv-guard: could NOT read PR state after <n> attempts — API/INFRA failure, NOT a join... | 1 | 11 | 6 | 0 | 33% | **yes** |
| [13](#pattern-13) | 18 | 17 | `cancel` | cancel-superseded-runs: GET repos/AI-Rosetta-Stone/ai-triad-research/actions/runs?event=pu... | 7 | 3 | 3 | 5 | 23% | **yes** |
| [14](#pattern-14) | 15 | 13 | `joint-gv-guard` | INFRA rate-limit: GitHub API quota exhausted (pool=core), resets=<time>; not a policy verd... | 2 | 10 | 3 | 0 | 20% |  |
| [15](#pattern-15) | 12 | 11 | `merge-approval` | B t<n>-approval: FAIL, T<n>, changes-request outstanding from Quality (<time>) | 12 | 0 | 0 | 0 | 0% | **yes** |
| [16](#pattern-16) | 11 | 11 | `test-powershell (n)` | [-] Returns a result for a valid debate ID <dur> (<dur>\|<dur>) | 3 | 8 | 0 | 0 | 0% | **yes** |
| [17](#pattern-17) | 10 | 9 | `evaluate` | t<n>-approval-guard: T<n> PR #<n> has an outstanding changes-request from `Quality` (<time... | 3 | 0 | 1 | 6 | 25% | **yes** |
| [18](#pattern-18) | 9 | 9 | `merge-approval` | B t<n>-approval: FAIL, T<n>, no reviewer-App approval review at <sha> from a T<n> reviewer... | 9 | 0 | 0 | 0 | 0% | **yes** |
| [19](#pattern-19) | 8 | 7 | `Record base ref (t/3687)` | <no-evidence> | 2 | 2 | 2 | 2 | 33% | **yes** |
| [20](#pattern-20) | 8 | 8 | `gate-self-health` | , retry announcements dropped (<dur>) | 8 | 0 | 0 | 0 | 0% | **yes** |
| [21](#pattern-21) | 8 | 8 | `merge-approval (compute)` | Unhandled error: Error [ERR_MODULE_NOT_FOUND]: Cannot find module '/home/runner/work/ai-tr... | 2 | 1 | 0 | 5 | 0% | **yes** |
| [22](#pattern-22) | 6 | 6 | `render-smoke` | Error: Installation process exited with code: <n> | 2 | 0 | 3 | 1 | 60% | **yes** |
| [23](#pattern-23) | 5 | 5 | `test-electron-vitest (n)` | × owner key in the env and the key store: no key-store read, no provider call with an owne... | 2 | 3 | 0 | 0 | 0% | **yes** |
| [24](#pattern-24) | 5 | 5 | `tier-check` | <no-evidence> | 2 | 2 | 0 | 1 | 0% | **yes** |
| [25](#pattern-25) | 5 | 4 | `test-server-prod-config` | × stage on an unreachable store fails closed (storage_unavailable), never throws <dur> | 3 | 1 | 1 | 0 | 20% | **yes** |

## Clusters that need a human decision

- `evaluate` - <no-evidence> (205 hits): Mixed resolution: code fix 54, rerun 32, re-trigger without code 103. No log evidence was collected (log expired or over the per-check sample cap).
- `ci-gate` - <no-evidence> (162 hits): No log evidence was collected (log expired or over the per-check sample cap).
- `consult-hold-guard` - <no-evidence> (126 hits): Mixed resolution: code fix 38, rerun 7, re-trigger without code 77. No log evidence was collected (log expired or over the per-check sample cap).
- `t1-approval-guard` - t<n>-approval-guard: FAILING (99 hits): Fixes are scattered: the most common location (taxonomy-editor/src/) was touched in only 10 of 31 fixes. Merged while still red in 52 of 99 cases: advisory, non-required or cascading. Fails together with 't1-approval-guard/evaluate' in most cases: likely Cascading.
- `merge-approval` - <no-evidence> (40 hits): No log evidence was collected (log expired or over the per-check sample cap).
- `consult-hold-guard` - consult-hold-guard: this PR carries the 'consult-hold' label — a mandatory consu... (40 hits): Mixed resolution: code fix 11, rerun 1, re-trigger without code 28. Fixes are scattered: the most common location (taxonomy-editor/src/) was touched in only 5 of 11 fixes.
- `ci-gate` - ci-gate: a gated job did not pass (see results above) (40 hits): Mixed resolution: code fix 24, rerun 2, re-trigger without code 13.
- `tier-check` - tier-check CRASHED: Error: pulls.get: RATE-LIMITED, re-run after <n>:<n>Z. GitHu... (39 hits): Mixed resolution: code fix 9, rerun 16, re-trigger without code 11. Fixes are scattered: the most common location (taxonomy-editor/src/) was touched in only 4 of 9 fixes.
- `cl-path-check` - cl-path-check CRASHED: Error: pulls.get: RATE-LIMITED, re-run after <n>:<n>Z. Gi... (34 hits): Mixed resolution: code fix 11, rerun 14, re-trigger without code 5. Fixes are scattered: the most common location (taxonomy-editor/src/) was touched in only 3 of 11 fixes.
- `evaluate` - t<n>-approval-guard CRASHED: Error: pulls.get: RATE-LIMITED, re-run after <n>:<n... (28 hits): Mixed resolution: code fix 7, rerun 11, re-trigger without code 10. Fixes are scattered: the most common location (research/comp-linguist/) was touched in only 2 of 7 fixes.
- `Record base ref (t/3687)` - record-base-ref: rate limited and the reset is <dur> away, past the <dur> cap. L... (26 hits): Mixed resolution: code fix 3, rerun 13, re-trigger without code 10. Fixes are scattered: the most common location (.github/ci/) was touched in only 1 of 3 fixes.
- `joint-gv-guard` - joint-gv-guard: could NOT read PR state after <n> attempts — API/INFRA failure, ... (18 hits): Mixed resolution: code fix 1, rerun 6, re-trigger without code 11.
- `cancel` - cancel-superseded-runs: GET repos/AI-Rosetta-Stone/ai-triad-research/actions/run... (18 hits): Fixes are scattered: the most common location (taxonomy-editor/src/) was touched in only 3 of 7 fixes.
- `merge-approval` - B t<n>-approval: FAIL, T<n>, changes-request outstanding from Quality (<time>) (12 hits): Fails together with 'CI/ci-gate' in most cases: likely Cascading.
- `test-powershell (n)` - [-] Returns a result for a valid debate ID <dur> (<dur>\|<dur>) (11 hits): Mixed resolution: code fix 3, rerun 0, re-trigger without code 8.
- `evaluate` - t<n>-approval-guard: T<n> PR #<n> has an outstanding changes-request from `Quali... (10 hits): Mixed resolution: code fix 3, rerun 1, re-trigger without code 0. Merged while still red in 6 of 10 cases: advisory, non-required or cascading.
- `merge-approval` - B t<n>-approval: FAIL, T<n>, no reviewer-App approval review at <sha> from a T<n... (9 hits): Fixes are scattered: the most common location (lib/debate/) was touched in only 3 of 9 fixes. Fails together with 'CI/ci-gate' in most cases: likely Cascading.
- `Record base ref (t/3687)` - <no-evidence> (8 hits): Mixed resolution: code fix 2, rerun 2, re-trigger without code 2. No log evidence was collected (log expired or over the per-check sample cap).
- `gate-self-health` - , retry announcements dropped (<dur>) (8 hits): Fails together with 'CI/ci-gate' in most cases: likely Cascading.
- `merge-approval (compute)` - Unhandled error: Error [ERR_MODULE_NOT_FOUND]: Cannot find module '/home/runner/... (8 hits): Mixed resolution: code fix 2, rerun 0, re-trigger without code 1. Merged while still red in 5 of 8 cases: advisory, non-required or cascading.
- `render-smoke` - Error: Installation process exited with code: <n> (6 hits): Mixed resolution: code fix 2, rerun 3, re-trigger without code 0.
- `test-electron-vitest (n)` - × owner key in the env and the key store: no key-store read, no provider call wi... (5 hits): Mixed resolution: code fix 2, rerun 0, re-trigger without code 3. Fails together with 'CI/ci-gate' in most cases: likely Cascading.
- `tier-check` - <no-evidence> (5 hits): Mixed resolution: code fix 2, rerun 0, re-trigger without code 2. No log evidence was collected (log expired or over the per-check sample cap).
- `test-server-prod-config` - × stage on an unreachable store fails closed (storage_unavailable), never throws... (5 hits): Fails together with 'CI/ci-gate' in most cases: likely Cascading.
- `test-electron (taxonomy-editor)` - ✘ <n> dependency violation error(s), <n> warning(s). <n> modules cruised. (4 hits): Fails together with 'CI/ci-gate' in most cases: likely Cascading.
- `test-electron-coverage` - FAIL ../server/__tests__/opedHttpAnonKeyless.test.ts > t/<n>: an anonymous POST ... (3 hits): Mixed resolution: code fix 2, rerun 0, re-trigger without code 1.
- `test-electron-coverage` - test-electron-coverage: expected <n> vitest shard blobs, found <n> -- a shard fa... (3 hits): Mixed resolution: code fix 2, rerun 1, re-trigger without code 0.
- `test-electron-vitest (n)` - apiMessage: "API rate limit exceeded" (3 hits): Fails together with 'CI/ci-gate' in most cases: likely Cascading.
- `merge-approval (compute)` - merge-approval: CANNOT EVALUATE: Error: pulls.get: RATE-LIMITED, re-run after <n... (3 hits): Mixed resolution: code fix 2, rerun 0, re-trigger without code 1. Fails together with 't1-approval-guard/evaluate' in most cases: likely Cascading.
- `test-powershell (n)` - [-] every -Model literal in tests/ names a model registered in ai-models.json <d... (3 hits): Fails together with 'CI/ci-gate' in most cases: likely Cascading.
- `test-powershell (n)` - [-] THREE CONCURRENT PUSHES: all pass, and their vitest runs never overlap (seri... (3 hits): Fails together with 'CI/ci-gate' in most cases: likely Cascading.

## Pattern details

<a id="pattern-1"></a>
### 1. `evaluate` - <no-evidence>

- **Frequency:** 205 hits in 142 PRs. Workflow: t1-approval-guard. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Resolution:** code fix 54, re-trigger without code 103, plain rerun 32, never recovered 16. Flaky likelihood 17%.
- **Fails together with:** CI/ci-gate (47x); t1-approval-guard/t1-approval-guard (27x); tier-check/t1-approval-guard (13x)
- **Fix commits that worked:**
  - fix(t/701): header symbols use --text-md; --text-base is not a token …
  - docs(t/281): real-app captures of the no-plain node (acc-beliefs-003)…
  - fix(chat): community Why is a collapsed disclosure beside How, at the…
- **Needs a decision:** Mixed resolution: code fix 54, rerun 32, re-trigger without code 103. No log evidence was collected (log expired or over the per-check sample cap).
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5597](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5597) (Unrecovered), [AI-Rosetta-Stone/ai-triad-research#5596](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5596) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5596](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5596) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5592](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5592) (Unrecovered), [AI-Rosetta-Stone/ai-triad-research#5591](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5591) (Retrigger)

<a id="pattern-2"></a>
### 2. `ci-gate` - <no-evidence>

- **Frequency:** 162 hits in 129 PRs. Workflow: CI. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Resolution:** code fix 132, re-trigger without code 7, plain rerun 9, never recovered 14. Flaky likelihood 6%.
- **Fails together with:** app:ai-triad-merge-approval/merge-approval (36x); t1-approval-guard/evaluate (36x); consult-hold-guard/consult-hold-guard (31x)
- **Fix commits that worked:**
  - t/808: theme prompt rules from Design (2-5 plain words, no camp name,…
  - t/746: cap sessions.dailyTokenBytesPerToken at 4; the gate header say…
  - t/746: /health dailyTokenBudget also reports the two effective config…
  - t/624 runbook: delta before dispatch and after shift; no other prod d…
  - fix(t/796): a tarball key in a lockfile resolution is refused (SO p/1…
- **Needs a decision:** No log evidence was collected (log expired or over the per-check sample cap).
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5634](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5634) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5628](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5628) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5628](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5628) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5623](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5623) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5621](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5621) (CodeFix)

<a id="pattern-3"></a>
### 3. `consult-hold-guard` - <no-evidence>

- **Frequency:** 126 hits in 89 PRs. Workflow: consult-hold-guard. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Resolution:** code fix 38, re-trigger without code 77, plain rerun 7, never recovered 4. Flaky likelihood 6%.
- **Fails together with:** CI/ci-gate (33x); app:ai-triad-merge-approval/merge-approval (14x); t1-approval-review-relay/relay (5x)
- **Fix commits that worked:**
  - fix(t/799): when drift is detected and the heal App is not configured…
  - t/746: read the ceiling, output cap and bytes-per-token ratio from co…
  - t/624 runbook: delta before dispatch and after shift; no other prod d…
  - fix(t/796): a tarball key in a lockfile resolution is refused (SO p/1…
  - fix(t/776): linear version-spec check (CodeQL js/redos on VERSION_SPE…
- **Needs a decision:** Mixed resolution: code fix 38, rerun 7, re-trigger without code 77. No log evidence was collected (log expired or over the per-check sample cap).
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5663](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5663) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5659](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5659) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5656](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5656) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5650](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5650) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5647](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5647) (Retrigger)

<a id="pattern-4"></a>
### 4. `t1-approval-guard` - t<n>-approval-guard: FAILING

- **Frequency:** 99 hits in 77 PRs. Workflow: merge-approval, consult-hold-guard, tier-check, cl-path-check, t1-approval-guard, Dependabot auto-merge, pull-request-target-sha-probe, Dependabot Lockfile Heal, foreign-commit-check, joint-gv-guard, CI, Stray File Guard, CodeQL SAST. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Resolution:** code fix 31, re-trigger without code 0, plain rerun 7, never recovered 61. Flaky likelihood 18%.
- **Fails together with:** t1-approval-guard/evaluate (77x); CI/ci-gate (52x); app:ai-triad-merge-approval/merge-approval (18x)
- **Where the fixes landed:** `taxonomy-editor/src/` (10x), `.github/workflows/` (7x), `operations/devops/` (6x), `lib/debate/` (6x), `.githooks/agent-file-owner.sh` (3x)
- **Fix commits that worked:**
  - test(t/936): pin the path anchor, password-only credentials, trailing…
  - t/859, t/879: inline Get-PesterPinImportWarning into Verify-Config; i…
  - t/869: Comp-Linguist edits: no invented attribution; allow the 'No so…
  - t/770: test two decisive disagreements through prepareSynthesisLists …
- **Needs a decision:** Fixes are scattered: the most common location (taxonomy-editor/src/) was touched in only 10 of 31 fixes. Merged while still red in 52 of 99 cases: advisory, non-required or cascading. Fails together with 't1-approval-guard/evaluate' in most cases: likely Cascading.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5731](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5731) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5708](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5708) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5684](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5684) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5673](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5673) (Unrecovered), [AI-Rosetta-Stone/ai-triad-research#5655](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5655) (Unrecovered)

Representative log signature:

```text
t1-approval-guard: FAILING
T1 PR #5731 has an outstanding changes-request from `Quality` (2026-12-01T04:39:57Z).
```

<a id="pattern-5"></a>
### 5. `merge-approval` - <no-evidence>

- **Frequency:** 40 hits in 38 PRs. Workflow: app ai-triad-merge-approval. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Resolution:** code fix 23, re-trigger without code 0, plain rerun 0, never recovered 17. Flaky likelihood 0%.
- **Fails together with:** CI/ci-gate (20x); consult-hold-guard/consult-hold-guard (9x); CI/test-electron-coverage (4x)
- **Fix commits that worked:**
  - t/763: tests for the 4-word minimum after the verdict word and the 40…
  - fix(t/701): header symbols use --text-md; --text-base is not a token …
  - docs(t/739): name the T1 reviewer roles where the approval rules are …
  - fix(t/618): the chat reply parse WARN maps the error to a fixed kind;…
- **Needs a decision:** No log evidence was collected (log expired or over the per-check sample cap).
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5597](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5597) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5596](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5596) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5593](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5593) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5591](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5591) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5590](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5590) (CodeFix)

<a id="pattern-6"></a>
### 6. `consult-hold-guard` - consult-hold-guard: this PR carries the 'consult-hold' label — a mandatory consult/review hold is OU...

- **Frequency:** 40 hits in 29 PRs. Workflow: consult-hold-guard. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** Refuse merge while a consult-hold label is present (40x)
- **Resolution:** code fix 11, re-trigger without code 28, plain rerun 1, never recovered 0. Flaky likelihood 2%.
- **Fails together with:** CI/ci-gate (7x); app:ai-triad-merge-approval/merge-approval (6x); cl-path-check/cl-path-check (3x)
- **Where the fixes landed:** `taxonomy-editor/src/` (5x), `operations/devops/` (3x), `.github/actions/` (1x), `.github/ci/` (1x), `.github/workflows/` (1x)
- **Fix commits that worked:**
  - t/929: the default arm keeps the exact old unencoded post_login_redir…
  - t/184: the draft create requires Content-Type application/json (415 b…
  - t/915: 120 RPM only when the call runs on the user's own key (client …
  - t/838: runbook for the version retention rules (age counts from write…
  - t/899: the merged header's block is server_source.requested_by (the d…
- **Needs a decision:** Mixed resolution: code fix 11, rerun 1, re-trigger without code 28. Fixes are scattered: the most common location (taxonomy-editor/src/) was touched in only 5 of 11 fixes.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5767](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5767) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5732](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5732) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5727](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5727) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5727](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5727) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5725](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5725) (CodeFix)

Representative log signature:

```text
Complete job name: consult-hold-guard
##[group]Run allnum() { for v in "$@"; do [[ "$v" =~ ^[0-9]+$ ]] || return 1; done; }
t/563 rate-limit-start: workflow=consult-hold-guard job=consult-hold-guard core used=23 reset=09:05:35Z graphql used=4 graphql_reset=1796115931 token=GITHUB_TOKEN token_env=GH_TOKEN resource=core header_used=23 header_re ...
##[group]Run # Make fail-closed EXPLICIT (mirror joint-gv-guard): GitHub's default run shell is
consult-hold label present: true
##[error]consult-hold-guard: this PR carries the 'consult-hold' label — a mandatory consult/review hold is OUTSTANDING, so merge is blocked (required gate; blocks human, agent, and server-side auto-merge alike). The outs ...
##[error]Process completed with exit code 1.
##[group]Run # Comma-joined, read with IFS=, (not whitespace), so an empty field can't shift the
```

<a id="pattern-7"></a>
### 7. `ci-gate` - ci-gate: a gated job did not pass (see results above)

- **Frequency:** 40 hits in 35 PRs. Workflow: CI. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** Block on any failed/cancelled gated job (40x)
- **Resolution:** code fix 24, re-trigger without code 13, plain rerun 2, never recovered 1. Flaky likelihood 5%.
- **Fails together with:** app:ai-triad-merge-approval/merge-approval (12x); consult-hold-guard/consult-hold-guard (6x); CI/test-powershell (5) (4x)
- **Where the fixes landed:** `taxonomy-editor/src/` (12x), `operations/devops/` (7x), `.github/workflows/` (3x), `deploy/azure/` (3x), `docs/pr-landing.md` (3x)
- **Fix commits that worked:**
  - test(t/936): pin the path anchor, password-only credentials, trailing…
  - t/929: the default arm keeps the exact old unencoded post_login_redir…
  - t/184: the draft create requires Content-Type application/json (415 b…
  - t/698: tests for CL p/70#232 - quote de?ned against a snapshot that s…
  - t/916: Explain retries a short 429 from our server (withShort429Retry…
- **Needs a decision:** Mixed resolution: code fix 24, rerun 2, re-trigger without code 13.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5731](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5731) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5727](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5727) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5725](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5725) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5723](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5723) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5718](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5718) (CodeFix)

Representative log signature:

```text
t/563 rate-limit-start: workflow=CI job=ci-gate core used=186 reset=05:18:39Z graphql used=5 graphql_reset=1796100981 token=GITHUB_TOKEN token_env=GH_TOKEN resource=core header_used=186 header_reset=1796102319 identity=n ...
##[group]Run echo "gated results -> success skipped success success cancelled cancelled skipped skipped skipped success success success success success skipped skipped success success"
gated results -> success skipped success success cancelled cancelled skipped skipped skipped success success success success success skipped skipped success success
##[group]Run node -e '
##[group]Run echo "::error::ci-gate: a gated job did not pass (see results above)"
##[error]ci-gate: a gated job did not pass (see results above)
##[error]Process completed with exit code 1.
##[group]Run actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1
```

<a id="pattern-8"></a>
### 8. `tier-check` - tier-check CRASHED: Error: pulls.get: RATE-LIMITED, re-run after <n>:<n>Z. GitHub API quota exhauste...

- **Frequency:** 39 hits in 29 PRs. Workflow: tier-check. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** Evaluate tier declaration (39x)
- **Resolution:** code fix 9, re-trigger without code 11, plain rerun 16, never recovered 3. Flaky likelihood 44%.
- **Fails together with:** cl-path-check/cl-path-check (13x); t1-approval-guard/evaluate (11x); CodeQL SAST/Record base ref (t/3687) (10x)
- **Where the fixes landed:** `taxonomy-editor/src/` (4x), `research/comp-linguist/` (2x), `scripts/AITriad/` (2x), `lib/debate/` (1x), `lib/sanitize/` (1x)
- **Fix commits that worked:**
  - t/899: the merged header's block is server_source.requested_by (the d…
  - docs(register): point the t/767 fact-check row at #5684 @ 3934bd699
  - feat(t/874): TS twin follows the PS rulings (CL p/70#210): letters-bo…
  - t/767: 'a named study' so generic attributions stay non-specifics (Co…
- **Needs a decision:** Mixed resolution: code fix 9, rerun 16, re-trigger without code 11. Fixes are scattered: the most common location (taxonomy-editor/src/) was touched in only 4 of 9 fixes.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5712](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5712) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5709](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5709) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5693](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5693) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5692](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5692) (Rerun), [AI-Rosetta-Stone/ai-triad-research#5690](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5690) (CodeFix)

Representative log signature:

```text
##[endgroup]
##[group]Run actions/github-script@3a2844b7e9c422d3c10d287c895573f7108da1b3
From https://github.com/AI-Rosetta-Stone/ai-triad-research
 * branch            main       -> FETCH_HEAD
GET /repos/AI-Rosetta-Stone/ai-triad-research/pulls/5712 - 403 with id 2828:29F9CA:DC3F8D:2B58F7A:6B0E0084 in 297ms
##[error]tier-check CRASHED: Error: pulls.get: RATE-LIMITED, re-run after 23:12Z. GitHub API quota exhausted.
    at withGitHubRetry (file:///tmp/tier-check-retry-JF59jn/github-retry.mjs:121:27)
    at process.processTicksAndRejections (node:internal/process/task_queues:104:5)
```

<a id="pattern-9"></a>
### 9. `cl-path-check` - cl-path-check CRASHED: Error: pulls.get: RATE-LIMITED, re-run after <n>:<n>Z. GitHub API quota exhau...

- **Frequency:** 34 hits in 27 PRs. Workflow: cl-path-check. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** Evaluate CL path-coupling rules (34x)
- **Resolution:** code fix 11, re-trigger without code 5, plain rerun 14, never recovered 4. Flaky likelihood 47%.
- **Fails together with:** tier-check/tier-check (12x); t1-approval-guard/evaluate (12x); CodeQL SAST/Record base ref (t/3687) (12x)
- **Where the fixes landed:** `taxonomy-editor/src/` (3x), `.github/workflows/` (2x), `scripts/AITriad/` (2x), `research/comp-linguist/` (2x), `operations/devops/` (2x)
- **Fix commits that worked:**
  - t/899: the merged header's block is server_source.requested_by (the d…
  - docs(register): point the t/767 fact-check row at #5684 @ 3934bd699
  - feat(t/874): TS twin follows the PS rulings (CL p/70#210): letters-bo…
  - t/767: 'a named study' so generic attributions stay non-specifics (Co…
  - fix(t/859): Invoke-PrePushPsLint.ps1 is a protected-script dependency…
- **Needs a decision:** Mixed resolution: code fix 11, rerun 14, re-trigger without code 5. Fixes are scattered: the most common location (taxonomy-editor/src/) was touched in only 3 of 11 fixes.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5712](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5712) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5709](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5709) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5693](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5693) (Unrecovered), [AI-Rosetta-Stone/ai-triad-research#5692](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5692) (Rerun), [AI-Rosetta-Stone/ai-triad-research#5690](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5690) (CodeFix)

Representative log signature:

```text
ℹ duration_ms 114.305158
##[group]Run actions/github-script@3a2844b7e9c422d3c10d287c895573f7108da1b3
From https://github.com/AI-Rosetta-Stone/ai-triad-research
 * branch                main       -> FETCH_HEAD
GET /repos/AI-Rosetta-Stone/ai-triad-research/pulls/5712 - 403 with id 4440:302ABD:DAE502:2B5FA1E:6B0E0084 in 169ms
##[error]cl-path-check CRASHED: Error: pulls.get: RATE-LIMITED, re-run after 23:12Z. GitHub API quota exhausted.
    at withGitHubRetry (file:///tmp/cl-path-check-retry-v6sHga/github-retry.mjs:121:27)
    at process.processTicksAndRejections (node:internal/process/task_queues:104:5)
```

<a id="pattern-10"></a>
### 10. `evaluate` - t<n>-approval-guard CRASHED: Error: pulls.get: RATE-LIMITED, re-run after <n>:<n>Z. GitHub API quota...

- **Frequency:** 28 hits in 21 PRs. Workflow: t1-approval-guard. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** Evaluate T1 approval (28x)
- **Resolution:** code fix 7, re-trigger without code 10, plain rerun 11, never recovered 0. Flaky likelihood 39%.
- **Fails together with:** cl-path-check/cl-path-check (9x); tier-check/tier-check (7x); CodeQL SAST/Record base ref (t/3687) (6x)
- **Where the fixes landed:** `research/comp-linguist/` (2x), `scripts/AITriad/` (2x), `taxonomy-editor/src/` (2x), `lib/debate/` (1x), `lib/sanitize/` (1x)
- **Fix commits that worked:**
  - t/899: the merged header's block is server_source.requested_by (the d…
  - docs(register): point the t/767 fact-check row at #5684 @ 3934bd699
  - feat(t/874): TS twin follows the PS rulings (CL p/70#210): letters-bo…
  - t/767: 'a named study' so generic attributions stay non-specifics (Co…
- **Needs a decision:** Mixed resolution: code fix 7, rerun 11, re-trigger without code 10. Fixes are scattered: the most common location (research/comp-linguist/) was touched in only 2 of 7 fixes.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5712](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5712) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5709](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5709) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5693](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5693) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5692](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5692) (Rerun), [AI-Rosetta-Stone/ai-triad-research#5690](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5690) (CodeFix)

Representative log signature:

```text
##[endgroup]
##[group]Run actions/github-script@3a2844b7e9c422d3c10d287c895573f7108da1b3
From https://github.com/AI-Rosetta-Stone/ai-triad-research
 * branch            main       -> FETCH_HEAD
GET /repos/AI-Rosetta-Stone/ai-triad-research/pulls/5712 - 403 with id 910A:1178FD:8540ED:1A6FAE9:6B0E0085 in 179ms
##[error]t1-approval-guard CRASHED: Error: pulls.get: RATE-LIMITED, re-run after 23:12Z. GitHub API quota exhausted.
    at withGitHubRetry (file:///tmp/t1-approval-guard-retry-plNtcv/github-retry.mjs:121:27)
    at process.processTicksAndRejections (node:internal/process/task_queues:104:5)
```

<a id="pattern-11"></a>
### 11. `Record base ref (t/3687)` - record-base-ref: rate limited and the reset is <dur> away, past the <dur> cap. Last error: { "messag...

- **Frequency:** 26 hits in 20 PRs. Workflow: CI. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** Post base-ref-record commit status (26x)
- **Resolution:** code fix 3, re-trigger without code 10, plain rerun 13, never recovered 0. Flaky likelihood 50%.
- **Fails together with:** cl-path-check/cl-path-check (7x); CI/ci-gate (4x); CodeQL SAST/CodeQL Analysis (4x)
- **Where the fixes landed:** `.github/ci/` (1x), `scripts/AITriad/` (1x), `lib/sanitize/` (1x), `lib/debate/` (1x), `lib/brief/` (1x)
- **Fix commits that worked:**
  - t/899: the merged header's block is server_source.requested_by (the d…
  - feat(t/874): TS twin follows the PS rulings (CL p/70#210): letters-bo…
  - t/724: the title-only rename exception is bounded: a title over 200 c…
- **Needs a decision:** Mixed resolution: code fix 3, rerun 13, re-trigger without code 10. Fixes are scattered: the most common location (.github/ci/) was touched in only 1 of 3 fixes.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5712](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5712) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5693](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5693) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5692](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5692) (Rerun), [AI-Rosetta-Stone/ai-triad-research#5690](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5690) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5683](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5683) (Retrigger)

Representative log signature:

```text
Prepare all required actions
Complete job name: Record base ref (t/3687)
##[group]Run allnum() { for v in "$@"; do [[ "$v" =~ ^[0-9]+$ ]] || return 1; done; }
t/563 rate-limit-start: workflow=CI job=record-base-ref core used=1838 reset=23:12:28Z graphql used=1 graphql_reset=1796082575 token=GITHUB_TOKEN token_env=GH_TOKEN resource=core header_used=1838 header_reset=1796080348  ...
##[group]Run set -uo pipefail
##[error]record-base-ref: rate limited and the reset is 612s away, past the 300s cap. Last error: { 	"message": "API rate limit exceeded for installation. If you reach out to GitHub Support for help, please include the r ...
##[error]Process completed with exit code 1.
##[group]Run # Comma-joined, read with IFS=, (not whitespace), so an empty field can't shift the
```

<a id="pattern-12"></a>
### 12. `joint-gv-guard` - joint-gv-guard: could NOT read PR state after <n> attempts — API/INFRA failure, NOT a joint-gv viola...

- **Frequency:** 18 hits in 13 PRs. Workflow: joint-gv-guard. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** Check joint-gv label + auto-merge state (18x)
- **Resolution:** code fix 1, re-trigger without code 11, plain rerun 6, never recovered 0. Flaky likelihood 33%.
- **Fails together with:** consult-hold-guard/consult-hold-guard (5x); CI/ci-gate (4x); CI/test-powershell (2) (2x)
- **Where the fixes landed:** `taxonomy-editor/src/` (1x)
- **Fix commits that worked:**
  - style(t/324): steps list and toggle use var(--text-xs); drop skp fall…
- **Needs a decision:** Mixed resolution: code fix 1, rerun 6, re-trigger without code 11.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5142](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5142) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5109](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5109) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5101](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5101) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5100](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5100) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5099](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5099) (Retrigger)

Representative log signature:

```text
Complete job name: joint-gv-guard
##[group]Run # Make fail-closed EXPLICIT (SO residual 2, e/202#7): GitHub's default run shell is
##[warning]joint-gv-guard: gh pr view attempt 1/3 failed — GraphQL: API rate limit already exceeded for site ID installation.  — retrying in 3s
##[warning]joint-gv-guard: gh pr view attempt 2/3 failed — GraphQL: API rate limit already exceeded for site ID installation.  — retrying in 6s
##[warning]joint-gv-guard: gh pr view attempt 3/3 failed — GraphQL: API rate limit already exceeded for site ID installation.  — retrying in 9s
##[error]joint-gv-guard: could NOT read PR state after 3 attempts — API/INFRA failure, NOT a joint-gv violation. Last error: GraphQL: API rate limit already exceeded for site ID installation. . A transient 5xx → re-run t ...
##[error]Process completed with exit code 1.
##[group]Run # Comma-joined, read with IFS=, (not whitespace), so an empty field can't shift the
```

<a id="pattern-13"></a>
### 13. `cancel` - cancel-superseded-runs: GET repos/AI-Rosetta-Stone/ai-triad-research/actions/runs?event=pull_request...

- **Frequency:** 18 hits in 17 PRs. Workflow: cancel-superseded-runs. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** Cancel superseded and closed-PR runs (18x)
- **Resolution:** code fix 7, re-trigger without code 3, plain rerun 3, never recovered 5. Flaky likelihood 23%.
- **Fails together with:** cl-path-check/cl-path-check (7x); CodeQL SAST/Record base ref (t/3687) (7x); joint-gv-guard/Record base ref (t/3687) (7x)
- **Where the fixes landed:** `taxonomy-editor/src/` (3x), `research/comp-linguist/` (2x), `.github/ci/` (1x), `scripts/AITriad/` (1x), `lib/sanitize/` (1x)
- **Fix commits that worked:**
  - t/899: the merged header's block is server_source.requested_by (the d…
  - docs(register): point the t/767 fact-check row at #5684 @ 3934bd699
  - feat(t/874): TS twin follows the PS rulings (CL p/70#210): letters-bo…
  - t/724: the title-only rename exception is bounded: a title over 200 c…
- **Needs a decision:** Fixes are scattered: the most common location (taxonomy-editor/src/) was touched in only 3 of 7 fixes.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5712](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5712) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5709](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5709) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5690](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5690) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5675](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5675) (Rerun), [AI-Rosetta-Stone/ai-triad-research#5674](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5674) (CodeFix)

Representative log signature:

```text
[command]/usr/bin/git config --local --unset includeif.gitdir:/github/workspace/.git/worktrees/*.path \/github\/runner_temp\/git\-credentials\-44849cda\-372a\-4555\-9b4d\-9ef40af6e125\.config
[command]/usr/bin/git submodule foreach --recursive git config --local --show-origin --name-only --get-regexp remote.origin.url
Removing credentials config '/home/runner/work/_temp/git-credentials-44849cda-372a-4555-9b4d-9ef40af6e125.config'
##[endgroup]
##[group]Run node operations/devops/cancel-superseded-runs.mjs
##[error]cancel-superseded-runs: GET repos/AI-Rosetta-Stone/ai-triad-research/actions/runs?event=pull_request&status=queued&per_page=100&page=1: RATE-LIMITED, re-run after the API quota resets (reset time unknown). GitHu ...
##[error]Process completed with exit code 1.
##[group]Run # Comma-joined, read with IFS=, (not whitespace), so an empty field can't shift the
```

<a id="pattern-14"></a>
### 14. `joint-gv-guard` - INFRA rate-limit: GitHub API quota exhausted (pool=core), resets=<time>; not a policy verdict, re-ru...

- **Frequency:** 15 hits in 13 PRs. Workflow: joint-gv-guard. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** Check joint-gv label + auto-merge state (15x)
- **Resolution:** code fix 2, re-trigger without code 10, plain rerun 3, never recovered 0. Flaky likelihood 20%.
- **Fails together with:** cl-path-check/cl-path-check (7x); CodeQL SAST/Record base ref (t/3687) (5x); t1-approval-guard/evaluate (5x)
- **Where the fixes landed:** `lib/sanitize/` (1x), `scripts/AITriad/` (1x), `taxonomy-editor/src/` (1x), `tests/fixtures/` (1x)
- **Fix commits that worked:**
  - t/899: the merged header's block is server_source.requested_by (the d…
  - feat(t/874): TS twin follows the PS rulings (CL p/70#210): letters-bo…
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5712](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5712) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5693](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5693) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5690](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5690) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5682](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5682) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5681](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5681) (Retrigger)

Representative log signature:

```text
Prepare all required actions
Complete job name: joint-gv-guard
##[group]Run allnum() { for v in "$@"; do [[ "$v" =~ ^[0-9]+$ ]] || return 1; done; }
t/563 rate-limit-start: workflow=joint-gv-guard job=joint-gv-guard core used=5000 reset=23:12:18Z graphql used=2 graphql_reset=1796082577 token=GITHUB_TOKEN token_env=GH_TOKEN resource=core header_used=5000 header_reset= ...
##[group]Run # Make fail-closed EXPLICIT (SO residual 2, e/202#7): GitHub's default run shell is
##[error]INFRA rate-limit: GitHub API quota exhausted (pool=core), resets=2026-11-30T23:12:17Z; not a policy verdict, re-run after the reset
##[error]Process completed with exit code 1.
##[group]Run # Comma-joined, read with IFS=, (not whitespace), so an empty field can't shift the
```

<a id="pattern-15"></a>
### 15. `merge-approval` - B t<n>-approval: FAIL, T<n>, changes-request outstanding from Quality (<time>)

- **Frequency:** 12 hits in 11 PRs. Workflow: app ai-triad-merge-approval. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Resolution:** code fix 12, re-trigger without code 0, plain rerun 0, never recovered 0. Flaky likelihood 0%.
- **Fails together with:** CI/ci-gate (7x); merge-approval/t1-approval-guard (5x); cancel-superseded-runs/cancel (1x)
- **Where the fixes landed:** `lib/debate/` (7x), `taxonomy-editor/src/` (5x)
- **Fix commits that worked:**
  - test(t/936): pin the path anchor, password-only credentials, trailing…
  - test(t/910): a failed reload does not wedge the replica; no timer lef…
  - test(t/896, t/910): failed copy keeps the data-root secret; legacy==t…
  - t/899: route-level test of download-merged through the real route and…
  - t/869: Comp-Linguist edits: no invented attribution; allow the 'No so…
- **Needs a decision:** Fails together with 'CI/ci-gate' in most cases: likely Cascading.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5731](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5731) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5724](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5724) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5715](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5715) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5712](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5712) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5684](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5684) (CodeFix)

Representative log signature:

```text
Head e22b8dea24edfd1121731ac614b59d6700bade72 of #5731.
Installation scope: OK, installed on AI-Rosetta-Stone/ai-triad-research only

#5731 at e22b8dea2: FAIL
  A gate-files: PASS, no gate files changed
  B t1-approval: FAIL, T1, changes-request outstanding from Quality (2026-12-01T04:39:57Z)
  C tier-honesty: PASS, declared T1; no path in the change needs a higher tier
  D design-gate: PASS, no user-facing files changed
```

<a id="pattern-16"></a>
### 16. `test-powershell (n)` - [-] Returns a result for a valid debate ID <dur> (<dur>\|<dur>)

- **Frequency:** 11 hits in 11 PRs. Workflow: CI. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** Run Pester tests with coverage (11x)
- **Resolution:** code fix 3, re-trigger without code 8, plain rerun 0, never recovered 0. Flaky likelihood 0%.
- **Fails together with:** CI/ci-gate (4x); cl-path-check/cl-path-check (2x); CI/gate-self-health (1x)
- **Where the fixes landed:** `deploy/azure/` (3x), `docs/pr-landing.md` (3x), `docs/ux/` (3x), `.github/actions/` (2x), `.github/workflows/` (2x)
- **Needs a decision:** Mixed resolution: code fix 3, rerun 0, re-trigger without code 8.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5695](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5695) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5693](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5693) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5691](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5691) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5690](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5690) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5689](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5689) (Retrigger)

Representative log signature:

```text
  [+] Set-NodeAphorism writes to graph_attributes.aphorism when generation succeeds 10ms (10ms|1ms)
  [+] Set-NodeAphorism leaves node untouched when generation fails (fail-open) 10ms (9ms|1ms)

Running tests from '/home/runner/work/ai-triad-research/ai-triad-research/tests/Get-DebateSessionState.Tests.ps1'
Describing Get-DebateSessionState
##[error][-] Returns a result for a valid debate ID 4ms (3ms|1ms)
##[group]Message
ValidationMetadataException: The argument is null or empty. Provide an argument that is not null or empty, and then try the command again.
```

<a id="pattern-17"></a>
### 17. `evaluate` - t<n>-approval-guard: T<n> PR #<n> has an outstanding changes-request from `Quality` (<time>).

- **Frequency:** 10 hits in 9 PRs. Workflow: t1-approval-guard. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** Evaluate T1 approval (10x)
- **Resolution:** code fix 3, re-trigger without code 0, plain rerun 1, never recovered 6. Flaky likelihood 25%.
- **Fails together with:** CI/ci-gate (2x); CI/test-powershell (5) (1x)
- **Where the fixes landed:** `lib/debate/` (2x), `deploy/azure/` (1x), `docs/pr-landing.md` (1x), `docs/review-routing.md` (1x), `docs/ux/` (1x)
- **Fix commits that worked:**
  - t/774: synthesis parse fallback salvages lists item by item instead o…
- **Needs a decision:** Mixed resolution: code fix 3, rerun 1, re-trigger without code 0. Merged while still red in 6 of 10 cases: advisory, non-required or cascading.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5731](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5731) (Unrecovered), [AI-Rosetta-Stone/ai-triad-research#5708](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5708) (Rerun), [AI-Rosetta-Stone/ai-triad-research#5684](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5684) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5673](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5673) (Unrecovered), [AI-Rosetta-Stone/ai-triad-research#5607](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5607) (Unrecovered)

Representative log signature:

```text
From https://github.com/AI-Rosetta-Stone/ai-triad-research
 * branch            main       -> FETCH_HEAD
From https://github.com/AI-Rosetta-Stone/ai-triad-research
 * branch            main       -> FETCH_HEAD
t1-approval-guard verdict: pass=false tier=T1 reason=changes-requested-outstanding blockers=[{"role":"Quality","at":"2026-12-01T04:39:57Z","source":"app-review"}]
##[error]t1-approval-guard: T1 PR #5731 has an outstanding changes-request from `Quality` (2026-12-01T04:39:57Z).
##[group]Run # Comma-joined, read with IFS=, (not whitespace), so an empty field can't shift the
t/314 rate-limit: workflow=t1-approval-guard job=evaluate core used=186 remaining=4814 limit=5000 reset=05:18:39Z graphql used=5 remaining=4995 limit=5000 token=GITHUB_TOKEN token_env=GH_TOKEN resource=core header_used=1 ...
```

<a id="pattern-18"></a>
### 18. `merge-approval` - B t<n>-approval: FAIL, T<n>, no reviewer-App approval review at <sha> from a T<n> reviewer role (Qua...

- **Frequency:** 9 hits in 9 PRs. Workflow: app ai-triad-merge-approval. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Resolution:** code fix 9, re-trigger without code 0, plain rerun 0, never recovered 0. Flaky likelihood 0%.
- **Fails together with:** CI/ci-gate (8x); CI/renderer-tsc (1x); consult-hold-guard/consult-hold-guard (1x)
- **Where the fixes landed:** `lib/debate/` (3x), `scripts/AITriad/` (3x), `taxonomy-editor/src/` (3x), `lib/ai-client/` (1x), `lib/sanitize/` (1x)
- **Fix commits that worked:**
  - t/698: tests for CL p/70#232 - quote de?ned against a snapshot that s…
  - t/878: move usePhoneStackFollowsOpenItem out from under NewDebateDial…
  - feat(t/874): TS twin: byte 9A (U+00DC) is s-caron only between two lo…
  - t/836: harvard comment carries the measured 6.39 (Design t/836)
  - t/721: settleOpEdRun takes the run's pool options, keeping the op-ed …
- **Needs a decision:** Fixes are scattered: the most common location (lib/debate/) was touched in only 3 of 9 fixes. Fails together with 'CI/ci-gate' in most cases: likely Cascading.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5723](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5723) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5694](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5694) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5690](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5690) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5687](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5687) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5680](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5680) (CodeFix)

Representative log signature:

```text
Head 8d0b840051f73b2c9c3f8f78289bad2afc03d75e of #5723.
Installation scope: OK, installed on AI-Rosetta-Stone/ai-triad-research only

#5723 at 8d0b84005: FAIL
  A gate-files: PASS, no gate files changed
  B t1-approval: FAIL, T1, no reviewer-App approval review at 8d0b84005 from a T1 reviewer role (Quality, Tech Lead, Security) other than the branch owner's; no reviewer-App approval review seen at this head (no-post-pus ...
  C tier-honesty: PASS, declared T1; no path in the change needs a higher tier
  D design-gate: PASS, no user-facing files changed
```

<a id="pattern-19"></a>
### 19. `Record base ref (t/3687)` - <no-evidence>

- **Frequency:** 8 hits in 7 PRs. Workflow: joint-gv-guard. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Resolution:** code fix 2, re-trigger without code 2, plain rerun 2, never recovered 2. Flaky likelihood 33%.
- **Fails together with:** CodeQL SAST/Record base ref (t/3687) (4x); tier-check/tier-check (4x); cl-path-check/cl-path-check (3x)
- **Fix commits that worked:**
  - fix(t/719): the server decides whether a visitor has questions; no em…
  - fix(t/534): review relay echo was cut by YAML at " #", so every relay…
- **Needs a decision:** Mixed resolution: code fix 2, rerun 2, re-trigger without code 2. No log evidence was collected (log expired or over the per-check sample cap).
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5591](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5591) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5583](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5583) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5581](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5581) (Rerun), [AI-Rosetta-Stone/ai-triad-research#5581](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5581) (Rerun), [AI-Rosetta-Stone/ai-triad-research#5551](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5551) (Unrecovered)

<a id="pattern-20"></a>
### 20. `gate-self-health` - , retry announcements dropped (<dur>)

- **Frequency:** 8 hits in 8 PRs. Workflow: CI. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** full operations/devops test suite (t/391) (7x); t/436 three concurrent pushes, 50 consecutive runs (blocking) (1x)
- **Resolution:** code fix 8, re-trigger without code 0, plain rerun 0, never recovered 0. Flaky likelihood 0%.
- **Fails together with:** CI/ci-gate (8x); app:ai-triad-merge-approval/merge-approval (6x); consult-hold-guard/consult-hold-guard (4x)
- **Where the fixes landed:** `operations/devops/` (5x), `.github/workflows/` (4x), `lib/ai-client/` (1x), `lib/debate/` (1x), `pnpm-lock.yaml` (1x)
- **Fix commits that worked:**
  - t/859, t/879: inline Get-PesterPinImportWarning into Verify-Config; i…
  - fix(t/859): Invoke-PrePushPsLint.ps1 is a protected-script dependency…
  - fix(t/75): the what-if verdict compares recipients as sets and refuse…
  - fix(t/751, t/752): merge-approval.yml sparse-checkout lists design-ga…
  - fix(t/92): SO condition -- staging-keyvault.bicep is a gate file, and…
- **Needs a decision:** Fails together with 'CI/ci-gate' in most cases: likely Cascading.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5708](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5708) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5683](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5683) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5675](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5675) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5601](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5601) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5525](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5525) (CodeFix)

Representative log signature:

```text
✔ NOT INFRA: a test step named "Run cache invalidation tests" (0.133761ms)
✔ NOT INFRA: a test step named "Run checkout flow e2e" (0.105117ms)
✔ NOT INFRA: Setup Python with a version that does not exist (0.1171ms)
✔ NOT INFRA: a setup step whose log was not read (0.094257ms)
✔ NOT INFRA: a guard policy verdict (consult-hold present) is a real block (0.100929ms)
##[error], retry announcements dropped (0.31453ms)
✔ settledBy: markers decide BEFORE any API call (Quality #5113 items 2-3) (0.792686ms)
✔ attempt cap: counted per head from comment markers; another head does not count (0.261029ms)
```

<a id="pattern-21"></a>
### 21. `merge-approval (compute)` - Unhandled error: Error [ERR_MODULE_NOT_FOUND]: Cannot find module '/home/runner/work/ai-triad-resear...

- **Frequency:** 8 hits in 8 PRs. Workflow: merge-approval. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** Evaluate and post merge-approval (8x)
- **Resolution:** code fix 2, re-trigger without code 1, plain rerun 0, never recovered 5. Flaky likelihood 0%.
- **Fails together with:** CI/ci-gate (2x); app:github-advanced-security/CodeQL (1x); consult-hold-guard/consult-hold-guard (1x)
- **Where the fixes landed:** `taxonomy-editor/src/` (2x)
- **Fix commits that worked:**
  - fix(t/666): the anonymous storage id comes from the raw signed cookie…
  - test(t/577): warm githubAPIBackend's import in userContentFailClosed.…
- **Needs a decision:** Mixed resolution: code fix 2, rerun 0, re-trigger without code 1. Merged while still red in 5 of 8 cases: advisory, non-required or cascading.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5538](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5538) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5535](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5535) (Unrecovered), [AI-Rosetta-Stone/ai-triad-research#5534](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5534) (Unrecovered), [AI-Rosetta-Stone/ai-triad-research#5533](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5533) (Unrecovered), [AI-Rosetta-Stone/ai-triad-research#5530](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5530) (Unrecovered)

Representative log signature:

```text
    at ModuleJob.syncLink (node:internal/modules/esm/module_job:276:33)
    at ModuleJob.link (node:internal/modules/esm/module_job:381:17) {
  code: 'ERR_MODULE_NOT_FOUND',
  url: 'file:///home/runner/work/ai-triad-research/ai-triad-research/operations/devops/role-review-verdicts.mjs'
}
##[error]Unhandled error: Error [ERR_MODULE_NOT_FOUND]: Cannot find module '/home/runner/work/ai-triad-research/ai-triad-research/operations/devops/role-review-verdicts.mjs' imported from /home/runner/work/ai-triad-resea ...
Post job cleanup.
Token revoked
```

<a id="pattern-22"></a>
### 22. `render-smoke` - Error: Installation process exited with code: <n>

- **Frequency:** 6 hits in 6 PRs. Workflow: CI. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** Install Chromium (Playwright, pinned @playwright/test 1.60.0) (6x)
- **Resolution:** code fix 2, re-trigger without code 0, plain rerun 3, never recovered 1. Flaky likelihood 60%.
- **Fails together with:** CI/ci-gate (3x); CI/renderer-tsc (1x); CI/test-electron (taxonomy-editor) (1x)
- **Where the fixes landed:** `.githooks/pre-push` (1x), `lib/debate/` (1x), `docs/ux/` (1x), `docs/tl-decomposition-rules.md` (1x), `docs/specs/` (1x)
- **Fix commits that worked:**
  - fix(debate-workspace): claim-map Design fixes: speaker eyebrow, lens …
- **Needs a decision:** Mixed resolution: code fix 2, rerun 3, re-trigger without code 0.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5493](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5493) (Unrecovered), [AI-Rosetta-Stone/ai-triad-research#5086](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5086) (Rerun), [AI-Rosetta-Stone/ai-triad-research#5084](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5084) (Rerun), [AI-Rosetta-Stone/ai-triad-research#5073](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5073) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5071](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5071) (CodeFix)

Representative log signature:

```text
E: Failed to fetch https://security.ubuntu.com/ubuntu/pool/main/x/xfonts-utils/xfonts-utils_7.7%2b7build1_amd64v3.deb  Temporary failure resolving 'security.ubuntu.com'
E: Failed to fetch https://security.ubuntu.com/ubuntu/pool/universe/x/xfonts-cyrillic/xfonts-cyrillic_1.0.5%2bnmu1build1_all.deb  Temporary failure resolving 'security.ubuntu.com'
E: Failed to fetch https://security.ubuntu.com/ubuntu/pool/universe/x/xfonts-scalable/xfonts-scalable_1.0.3-1.3build1_all.deb  Temporary failure resolving 'security.ubuntu.com'
E: Unable to fetch some archives, maybe run apt update or try with --fix-missing?
Failed to install browsers
Error: Installation process exited with code: 100
##[error]Process completed with exit code 1.
Post job cleanup.
Pruning is unnecessary.
```

<a id="pattern-23"></a>
### 23. `test-electron-vitest (n)` - × owner key in the env and the key store: no key-store read, no provider call with an owner key <dur...

- **Frequency:** 5 hits in 5 PRs. Workflow: CI. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** Test shard 2/3 (coverage collected; thresholds enforced after the merge) (5x)
- **Resolution:** code fix 2, re-trigger without code 3, plain rerun 0, never recovered 0. Flaky likelihood 0%.
- **Fails together with:** CI/ci-gate (4x); CI/test-electron-coverage (3x); app:ai-triad-merge-approval/merge-approval (1x)
- **Where the fixes landed:** `docs/specs/` (1x), `taxonomy-editor/src/` (1x)
- **Fix commits that worked:**
  - docs(spec): 6.2 degraded summary is not a second document in evidence…
  - test(t/630): opedHttpAnonKeyless stubs the grounding query embedding;…
- **Needs a decision:** Mixed resolution: code fix 2, rerun 0, re-trigger without code 3. Fails together with 'CI/ci-gate' in most cases: likely Cascading.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5527](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5527) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5482](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5482) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5480](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5480) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5446](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5446) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5419](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5419) (Retrigger)

Representative log signature:

```text
      "AZURE_BRIEF_EXPORTS_CONTAINER"
    ]
 ✓ ../../../lib/debate/debateEngine/soulResolution.test.ts (7 tests) 12ms
 ❯ ../server/__tests__/opedHttpAnonKeyless.test.ts (2 tests | 2 failed) 15060ms
   ❯ t/501: an anonymous POST /api/oped-sets over HTTP never uses an owner key (2)
     × owner key in the env and the key store: no key-store read, no provider call with an owner key 15042ms (retry x1)
     × owner key only in the key store (_local slot): no key-store read, no provider call with an owner key 16ms (retry x1)
stderr | ../main/__tests__/aiHandlers.callLog.test.ts
DATA-ROOT-GUARD-INSTALLED mode=block roots=["/home/runner/work/ai-triad-research/ai-triad-research/ai-triad-data"]
```

<a id="pattern-24"></a>
### 24. `tier-check` - <no-evidence>

- **Frequency:** 5 hits in 5 PRs. Workflow: tier-check. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Resolution:** code fix 2, re-trigger without code 2, plain rerun 0, never recovered 1. Flaky likelihood 0%.
- **Fails together with:** app:ai-triad-merge-approval/merge-approval (1x); cl-path-check/cl-path-check (1x); CodeQL SAST/Record base ref (t/3687) (1x)
- **Fix commits that worked:**
  - t/580: fixed-rounds fallback only when adaptive diagnostics are absen…
  - fix(t/534): review relay echo was cut by YAML at " #", so every relay…
- **Needs a decision:** Mixed resolution: code fix 2, rerun 0, re-trigger without code 2. No log evidence was collected (log expired or over the per-check sample cap).
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5531](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5531) (Unrecovered), [AI-Rosetta-Stone/ai-triad-research#5526](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5526) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5487](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5487) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5482](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5482) (Retrigger), [AI-Rosetta-Stone/ai-triad-research#5474](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5474) (CodeFix)

<a id="pattern-25"></a>
### 25. `test-server-prod-config` - × stage on an unreachable store fails closed (storage_unavailable), never throws <dur>

- **Frequency:** 5 hits in 4 PRs. Workflow: CI. Repos: AI-Rosetta-Stone/ai-triad-research.
- **Failing step:** Run server test suite (ALLOWED_ORIGINS=empty, production CORS config) (5x)
- **Resolution:** code fix 3, re-trigger without code 1, plain rerun 1, never recovered 0. Flaky likelihood 20%.
- **Fails together with:** CI/ci-gate (4x); app:ai-triad-merge-approval/merge-approval (1x); consult-hold-guard/consult-hold-guard (1x)
- **Where the fixes landed:** `taxonomy-editor/src/` (2x), `.github/dependabot.yml` (1x), `.github/workflows/` (1x), `deploy/azure/` (1x), `operations/devops/` (1x)
- **Fix commits that worked:**
  - feat(t/584): domain seeding stores a status-neutral sentence for the …
  - t/585: desktop node-source index folds legacy-manifest chunks into th…
  - test(t/549): same entry staged twice with the stale condition is ackn…
- **Needs a decision:** Fails together with 'CI/ci-gate' in most cases: likely Cascading.
- **Examples:** [AI-Rosetta-Stone/ai-triad-research#5521](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5521) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5482](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5482) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5459](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5459) (CodeFix), [AI-Rosetta-Stone/ai-triad-research#5419](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5419) (Rerun), [AI-Rosetta-Stone/ai-triad-research#5419](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5419) (Retrigger)

Representative log signature:

```text
       ✓ an upload that landed but then failed its condition is acknowledged: latestWins with no entry (409 BlobAlreadyExists) 11ms
       ✓ staging the same entry twice with the stale condition acknowledges both (absent, then etag) 31ms
       ✓ a failed condition against someone else's write is still precondition_failed (control) 10ms
       ✓ rebaseEntry: a rebase that landed but then got a 412 on retry is "rebased", not "changed" 17ms
       ✓ baseSha null (absent when staged) round-trips, distinct from "unknown" 9ms
     × stage on an unreachable store fails closed (storage_unavailable), never throws 20009ms
(node:3588) MaxListenersExceededWarning: Possible EventEmitter memory leak detected. 11 SIGUSR2 listeners added to [process]. MaxListeners is 10. Use emitter.setMaxListeners() to increase limit
(Use `node --trace-warnings ...` to show where the warning was created)
 ✓ ../server/__tests__/writeFileIfAbsent.test.ts (33 tests) 52ms
```

## Flaky checks (a plain rerun fixed them)

| Check | Rerun-fixed | Top signature |
|---|---:|---|
| `t1-approval-guard/evaluate` | 44 | t<n>-approval-guard CRASHED: Error: pulls.get: RATE-LIMITED, re-run after <n>:<n>Z. GitHub API quota exhausted... |
| `joint-gv-guard/Record base ref (t/3687)` | 17 | gh: API rate limit exceeded for installation. If you reach out to GitHub Support for help, please include the ... |
| `tier-check/tier-check` | 16 | tier-check CRASHED: Error: pulls.get: RATE-LIMITED, re-run after <n>:<n>Z. GitHub API quota exhausted. |
| `CI/Record base ref (t/3687)` | 14 | record-base-ref: rate limited and the reset is <dur> away, past the <dur> cap. Last error: { "message": "API r... |
| `cl-path-check/cl-path-check` | 14 | cl-path-check CRASHED: Error: pulls.get: RATE-LIMITED, re-run after <n>:<n>Z. GitHub API quota exhausted. |
| `CodeQL SAST/Record base ref (t/3687)` | 12 | gh: API rate limit exceeded for installation. If you reach out to GitHub Support for help, please include the ... |
| `CodeQL SAST/CodeQL Analysis` | 12 | API rate limit exceeded for installation. If you reach out to GitHub Support for help, please include the requ... |
| `CI/ci-gate` | 11 | ci-gate: a gated job did not pass (see results above) |
| `joint-gv-guard/joint-gv-guard` | 9 | joint-gv-guard: could NOT read PR state after <n> attempts — API/INFRA failure, NOT a joint-gv violation. Last... |
| `consult-hold-guard/consult-hold-guard` | 8 | consult-hold-guard: this PR carries the 'consult-hold' label — a mandatory consult/review hold is OUTSTANDING,... |
| `CI/t1-approval-guard` | 7 | Error: pulls.get #<n>: RATE-LIMITED, re-run after <n>:<n>Z. GitHub API quota exhausted. |
| `t1-approval-guard/t1-approval-guard` | 6 | t<n>-approval-guard: FAILING |
| `CI/test-electron-coverage` | 4 | × stamps config_revision and working_tree_state onto the persisted entry <dur> |
| `CI/test-electron-vitest (n)` | 4 | × stamps config_revision and working_tree_state onto the persisted entry <dur> |
| `cancel-superseded-runs/cancel` | 3 | cancel-superseded-runs: GET repos/AI-Rosetta-Stone/ai-triad-research/actions/runs?event=pull_request&status=qu... |

## Review threads resolved by a later commit

- Review threads: 15 in total, 12 resolved, 11 resolved after a later commit.
- PRs with a changes-requested review: 16 (15 later merged).
- Reviewers whose threads were fixed by a commit: github-advanced-security (11)
- Most-commented locations: `operations/devops/` (8), `taxonomy-editor/src/` (3)

| PR | File | Ask |
|---|---|---|
| [AI-Rosetta-Stone/ai-triad-research#5659](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5659) | `operations/devops/container-trivy-install-workflow.test.mjs:` | CodeQL / Incomplete string escaping or encoding This does not escape backslash characters in the input. Show more details |
| [AI-Rosetta-Stone/ai-triad-research#5616](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5616) | `operations/devops/t1-approval-guard-predicate.mjs:` | CodeQL / Inefficient regular expression This part of the regular expression may cause exponential backtracking on strings starting with '0-0' and cont... |
| [AI-Rosetta-Stone/ai-triad-research#5616](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5616) | `operations/devops/t1-approval-guard-predicate.mjs:` | CodeQL / Inefficient regular expression This part of the regular expression may cause exponential backtracking on strings starting with '0 <0' and con... |
| [AI-Rosetta-Stone/ai-triad-research#5538](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5538) | `taxonomy-editor/src/server/security/anonSessionSecret.ts:` | CodeQL / Potential file system race condition The file may have changed since it was checked. Show more details |
| [AI-Rosetta-Stone/ai-triad-research#5524](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5524) | `taxonomy-editor/src/server/authGates.ts:82` | CodeQL / User-controlled bypass of security check This condition guards a sensitive action, but a user-provided value controls it. This condition guar... |
| [AI-Rosetta-Stone/ai-triad-research#5524](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5524) | `taxonomy-editor/src/server/authGates.ts:121` | CodeQL / User-controlled bypass of security check This condition guards a sensitive action, but a user-provided value controls it. Show more details |
| [AI-Rosetta-Stone/ai-triad-research#5465](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5465) | `operations/devops/gate-path-walk.mjs:` | CodeQL / Inefficient regular expression This part of the regular expression may cause exponential backtracking on strings starting with '(join-path\t$... |
| [AI-Rosetta-Stone/ai-triad-research#5414](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5414) | `operations/devops/installation-snapshot.mjs:` | CodeQL / Potential file system race condition The file may have changed since it was checked. Show more details |
| [AI-Rosetta-Stone/ai-triad-research#5113](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5113) | `operations/devops/my-prs.mjs:` | CodeQL / Potential file system race condition The file may have changed since it was checked. Show more details |
| [AI-Rosetta-Stone/ai-triad-research#5113](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5113) | `operations/devops/my-prs.mjs:` | CodeQL / Insecure temporary file Insecure creation of file in the os temp dir. Show more details |
| [AI-Rosetta-Stone/ai-triad-research#5113](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5113) | `operations/devops/my-prs.mjs:129` | CodeQL / File data in outbound network request Outbound network request depends on file data. Show more details |

Changes-requested reviews (sample):

| PR | State | Reviewer | Ask |
|---|---|---|---|
| [AI-Rosetta-Stone/ai-triad-research#5673](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5673) | MERGED | ai-triad-reviewer-jpsnover | Changes requested (Quality): #5673 at 92c433d, t/843 Blocking: rotating a phone with a community debate open drops the community selection. DebateTab.... |
| [AI-Rosetta-Stone/ai-triad-research#5607](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5607) | MERGED | ai-triad-reviewer-jpsnover | Changes requested (Quality): #5607 at a258e95, t/784 (T1). Four behaviours have no test. The prompt and wiring changes are approved as they stand. Req... |
| [AI-Rosetta-Stone/ai-triad-research#5603](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5603) | MERGED | ai-triad-reviewer-jpsnover | Changes requested (Quality): #5603 at ffed043, t/775 and t/774 only (T1; #5602's two commits are covered by my approval there). The code reads right; ... |
| [AI-Rosetta-Stone/ai-triad-research#5602](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5602) | MERGED | ai-triad-reviewer-jpsnover | Changes requested (Quality): #5602 at b637a41, t/770 (T1). One rule has no test. Everything else is approved as it stands. Requested, in synthesisOrde... |
| [AI-Rosetta-Stone/ai-triad-research#5600](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5600) | MERGED | ai-triad-reviewer-jpsnover | Changes requested (Quality): #5600 at 49ffc80, t/771 (T1). Two behaviours have no test. Everything else is approved as it stands. Requested, in factCh... |
| [AI-Rosetta-Stone/ai-triad-research#5598](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5598) | MERGED | ai-triad-reviewer-jpsnover | Changes requested (Quality): #5598 at 418eac8, t/769 (T1). Three of the four places that apply the order have no test. Everything else is approved as ... |
| [AI-Rosetta-Stone/ai-triad-research#5597](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5597) | MERGED | ai-triad-reviewer-jpsnover | Changes requested (Quality): #5597 at 4795327, t/763 (T1). Two rules the PR states have no test. Everything else is approved as it stands. Requested, ... |
| [AI-Rosetta-Stone/ai-triad-research#5591](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5591) | MERGED | ai-triad-reviewer-jpsnover | Changes requested (Quality): at 93677d2, the renderer train (T1). One item: a fix on the train has no regression test. Everything else is approved as ... |
| [AI-Rosetta-Stone/ai-triad-research#5590](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5590) | MERGED | ai-triad-reviewer-jpsnover | Changes requested (Quality): at 624bb4a, the server train (T2). One code fix, in t/618's follow-up; the rest reads right. Full detail is on t/618. Req... |
| [AI-Rosetta-Stone/ai-triad-research#5497](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5497) | MERGED | ai-triad-reviewer-jpsnover | Changes requested (Design): #5497 at 79b7aeee3, for the t/595 part only (Why and How in the read-only community chat). The t/298 / t/584-stopgap part ... |
| [AI-Rosetta-Stone/ai-triad-research#5414](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5414) | MERGED | ai-triad-reviewer-jpsnover | Changes requested (Security) at 69a2118 (t/486). The script logic matches my copy; the header and the test file are fine. Required before approval: a ... |
| [AI-Rosetta-Stone/ai-triad-research#5262](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5262) | MERGED | ai-triad-reviewer-jpsnover | Changes requested (Quality): the second npm entry for directory / makes the Dependabot config invalid, at 7a6bdcb. Must fix: the new monthly majors-on... |

## Merge state: branches brought up to date, queue removals

- PRs that merged the base branch into the head (BEHIND or DIRTY fixed with a merge commit): 53, of which 45 merged.
- PRs with a force-push (BEHIND or DIRTY fixed with a rebase, or history rewritten): 40, of which 33 merged.
- GitHub does not keep a history of mergeStateStatus, so DIRTY and BEHIND cannot be told apart after the fact. The two counts above are the observable fixes.

| Merge-queue removal reason | Count | PRs later merged | Examples |
|---|---:|---:|---|
| merged | 422 | 422 | [#5045](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5045), [#5046](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5046), [#5047](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5047) |
| failed_checks | 22 | 18 | [#5045](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5045), [#5063](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5063), [#5067](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5067) |
| manual | 9 | 8 | [#5079](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5079), [#5085](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5085), [#5156](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5156) |
| merge_conflict | 5 | 5 | [#5109](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5109), [#5110](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5110), [#5193](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5193) |
| checks_timed_out | 1 | 1 | [#5619](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5619) |

Auto-merge was disabled 126 times. Reasons: Manually disabled by user (117); Pull request was closed (9)

## PRs closed without merging

78 PRs were closed unmerged. The reason is taken from the last comment, when there is one.

| Reason | Count | Examples |
|---|---:|---|
| Superseded by another PR | 29 | [ai-triad-research#5674](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5674), [ai-triad-research#5654](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5654), [ai-triad-research#5651](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5651), [ai-triad-research#5638](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5638) |
| Other (stated, unclassified) | 21 | [ai-triad-research#5709](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5709), [ai-triad-research#5676](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5676), [ai-triad-research#5618](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5618), [ai-triad-research#5577](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5577) |
| CI could not be made green | 11 | [ai-triad-research#5587](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5587), [ai-triad-research#5586](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5586), [ai-triad-research#5585](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5585), [ai-triad-research#5584](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5584) |
| Already landed / duplicate | 8 | [ai-triad-research#5588](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5588), [ai-triad-research#5582](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5582), [ai-triad-research#5579](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5579), [ai-triad-research#5550](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5550) |
| Stale or conflicting | 4 | [ai-triad-research#5512](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5512), [ai-triad-research#5292](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5292), [ai-triad-research#5135](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5135), [ai-triad-research#5112](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5112) |
| No longer needed | 3 | [ai-triad-research#5617](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5617), [ai-triad-research#5506](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5506), [ai-triad-research#5297](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5297) |
| Merge-queue ejection | 2 | [ai-triad-research#5493](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5493), [ai-triad-research#5492](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5492) |

Stated reasons (sample):

- [AI-Rosetta-Stone/ai-triad-research#5709](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5709): Closed per TL ruling (p/140#148): CL register docs ride the weekly docs train (#5704). The three commits are on origin branch docs/weekly-2026-49-cl-register for Documentation to take; see #5674 (also closed) for the sam...
- [AI-Rosetta-Stone/ai-triad-research#5676](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5676): t1-approval-guard: OK — not a T1 PR.
- [AI-Rosetta-Stone/ai-triad-research#5674](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5674): Superseded by #5709: enqueue-pr refused this head branch as not a landing vehicle.
- [AI-Rosetta-Stone/ai-triad-research#5654](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5654): Superseded by #5657 (head feat/t827-synthesis-round2, the same commit 7a98e20, no content change): the pinned enqueue refuses the head branch 'feat/t827' as not_a_vehicle (a feature PR branch must be feat/t-), and a head...
- [AI-Rosetta-Stone/ai-triad-research#5651](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5651): Closed in favour of the joint PR #5654 (feat/t827), per the TL (p/32#253, #255). #5651 failed renderer-tsc because widening the builder's nav key union broke main's SynthesisPanel.tsx; #5654 carries the same three commit...
- [AI-Rosetta-Stone/ai-triad-research#5638](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5638): Superseded by #5665: the same head commit dcc4b32 on branch feat/t811-spend-brakes (the landing-vehicle rule wants feat/t-), no content change. Closing this one; Security, SO and the TL re-stamp on #5665.
- [AI-Rosetta-Stone/ai-triad-research#5624](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5624): Superseded by #5625 (same tree, incident vehicle for t/739).
- [AI-Rosetta-Stone/ai-triad-research#5620](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5620): Superseded by #5666: the same head commit 07ae996 on branch feat/t723-anon-limits (the landing-vehicle rule wants feat/t-), no content change. Closing this one; Security, SO, Quality, Design and the TL re-stamp on #5666....
- [AI-Rosetta-Stone/ai-triad-research#5618](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5618): This pull request was built based on a group rule. Closing it will not ignore any of these versions in future pull requests. To ignore these dependencies, configure ignore rules in dependabot.yml
- [AI-Rosetta-Stone/ai-triad-research#5617](https://github.com/AI-Rosetta-Stone/ai-triad-research/pull/5617): Looks like these dependencies are updatable in another way, so this is no longer needed.

