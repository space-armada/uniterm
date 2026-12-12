# CI first-try failures, second measurement

<!-- session-report owner: work-queue run of 2026-12-11, task T1 -->

This report compares a second measurement of first-try CI failures with the baseline in
[CI first-try failures](20261205-ci-first-try-failures.md). `make ci-waiting-evidence` reported the check as fired on
2026-12-11, with 60 of 50 runs.

## How it was measured

```sh
make ci-first-try-report SINCE=2026-12-05T19:08:00Z
```

The window is 2026-12-05 19:08 UTC to 2026-12-12 01:19 UTC. It holds 61 runs across 41 pull requests. The command
reads GitHub, so it ran with the sandbox off. GitHub served every failed job's log.

The baseline's definitions hold here: the unit is a run, a retry is a rerun of the same commit, and a run that changed
only documents is left out.

## Results beside the baseline

| Measure | Baseline, 12-01 to 12-05 | Second, 12-05 to 12-12 |
| --- | --- | --- |
| Runs | 63 across 34 pull requests | 61 across 41 pull requests |
| Runs whose first try failed | 45, 71% | 26, 43% |
| Runs that failed and then passed on a rerun of the same commit | 17, 27% | 6, 10% |
| Runs that ended green | 35 | 41 |
| Green runs that took one attempt | 18 of 35 | 35 of 41 |
| Runs that ended failed or cancelled | 23 failed, 5 cancelled | 14 failed, 6 cancelled |
| Failed jobs | 61 | 28 |
| Distinct failing tests | 52 | 32 |
| Tests that failed on two or more branches | 10 | 0 |

| Minutes, median and p90 | Baseline | Second |
| --- | --- | --- |
| Wall time of a run that passed first try | 33.2, 47.3 | 39.4, 60.5 |
| macOS runner minutes of a run that passed first try | 88.4, 100.0 | 109.9, 134.2 |
| A passing `package` job | 31.7, 35.0 | 37.6, 43.3 |
| A passing `app` shard | 18.1, 21.9 | 24.1, 30.0 |
| Wall time of one rerun | 25.6, 36.7 | 34.3, 38.7 |
| First start to green, for a run that needed a rerun | 77.9, 174.4 | 85.9, 134.7 |

The runs used 6,870 macOS runner minutes, against 6,420. Reruns took 8% of them, down from 18%. Jobs that failed
took 11%, down from 23%.

The script sorts the 26 failed first tries by the baseline's rule:

| Kind | Baseline | Second |
| --- | --- | --- |
| Proven flake, the same commit passed on a rerun | 17 | 6 |
| Likely flake, every failing test also failed on another branch | 4 | 0 |
| The branch's own failure, or a job that named no test | 24 | 20 |

## The baseline's four questions

- **Did the fixes hold?** Yes, by this measure. No test failed on two or more branches. The baseline listed ten, and
  three of them were marked "fixed, awaiting clean runs". None of the ten returns in that list. This report did not
  read which single-branch tests failed, so it cannot say whether any of the ten failed once.
- **Is the rerun rate down?** Yes. Runs that passed on a rerun fell from 27% to 10%. That is the floor of the flake
  rate. The first-try failure rate, its ceiling, fell from 71% to 43%.
- **Where do the remaining failures sit?** Mostly in a branch's own work. 20 of the 26 failed first tries are the
  branch's own failure or a job that named no test. Failed tests by package target: `BrowserAppletTests` 7,
  `BrowserInspectorTests` 3, `WindowKitTests` 2, and one each in `TextViewerAppletTests`, `ExecDriverTests`, and
  `ScriptHostTests`. The baseline had 27 in `BrowserAppletTests` and 19 in `TextViewerAppletTests`.
- **Is the sample different?** Yes. The baseline was mostly one landing run of small pull requests. This window holds
  more pull requests with fewer pushes each, 61 runs across 41, against 63 across 34.

## What got slower

Every timing rose. A passing `package` job takes a median of 37.6 minutes, up from 31.7, and a passing `app` shard
24.1, up from 18.1. Median package test time on CI is 1,618 s, from 13 logs, against about 1,337 s. A run that passes
first try now costs a median of 110 macOS runner minutes, up from 88.

The suite grew over the window. The local full package suite took about 17 minutes on 2026-12-11, against 2 to 5
minutes in the command history through 2026-11-28. The split of the package job into two halves landed inside this
window, so the `package` job figure mixes both shapes.

## Selecting package tests by reach

The baseline asked whether running only the test targets a change can reach is worth a proposal. It set the bar:
first-try failures stay high and still cluster in targets most pull requests do not reach.

| Measure | Baseline | Second |
| --- | --- | --- |
| Package test seconds a pull request would skip, median | 28% of about 1,337 s | 17% of 1,618 s |
| Pull requests that change a build-wide file, and so run everything | 11 of 34 | 17 of 41 |

| Test target | Seconds | Failed tests | Pull requests that still run it |
| --- | --- | --- | --- |
| `BrowserAppletTests` | 435 | 7 | 29 of 41 |
| `WindowKitTests` | 377 | 2 | 34 of 41 |
| `BrowserInspectorTests` | 172 | 3 | 20 of 41 |
| `TextViewerAppletTests` | 166 | 1 | 30 of 41 |
| `ExecDriverTests` | 100 | 1 | 25 of 41 |
| `ScriptHostTests` | 82 | 1 | 30 of 41 |
| `ImageViewerAppletTests` | 77 | 0 | 24 of 41 |
| `MapViewerAppletTests` | 44 | 0 | 25 of 41 |

The bar is not met. Failures fell, and the share of time a pull request would skip fell too, from 28% to 17%. The
target with the most failures still runs on 29 of 41 pull requests. The case for selection is weaker than at the
baseline.

## What this leaves

- The flake work the baseline described has paid off by these numbers. Nothing here asks for a new proposal.
- The growing cost is run time, not reruns. `spec/reports/20261205-ci-package-job-speed.md` tracks the package job
  against its time limit.
- The check in `scripts/ci-waiting-evidence.sh` now starts at this window's end, 2026-12-12 01:19:18 UTC, and names
  this report as the one to compare with. A third measurement after 50 more runs would show whether 43% holds once
  the fixes are no longer new. Remove the check when nothing is left to watch.

## Limits of the numbers

The baseline's limits apply unchanged. Two more apply here:

- The script printed no list of single-branch failing tests, so this report names targets, not tests.
- The window holds this project's change from one package job to two, so the `package` job times are not one shape.
