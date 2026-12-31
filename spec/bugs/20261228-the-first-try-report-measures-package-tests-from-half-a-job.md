# The first-try report measures package tests from half a job

**Status:** open
**Purpose:** the report's last section says what running only the package test targets a change reaches would skip, and
which targets are slowest: the comment above that code in `main` of `scripts/ci-first-try-report.py`, and UTERM-088's
Motivation, `spec/proposals/UTERM-088-ci-runs-the-tests-a-change-can-reach.md` lines 78 to 85.
**Reach:** whoever runs `make ci-first-try-report` when `make ci-waiting-evidence` says the next measurement is due, and
whoever reads the report it feeds. The fourth measurement, `spec/reports/20261230-ci-first-try-fourth-measurement.md`,
met it: its seconds come from 1 log, and its target table lists no target of half 0.
**Estimate:** small, in `scripts/ci-first-try-report.py` and its fixture in `scripts/test-ci.sh`. One open design
decision: where times come from, and what prints, when a window holds no whole log of one half.

## Observed

`scripts/ci-first-try-report.py` takes package test times from failed package jobs, and keeps a log only when its tests
total more than 900 seconds. The rule is meant to drop a job that stopped early. Since "Split CI's package tests into
two jobs by test target", each log holds one half, and the rule fails both ways:

- It drops whole logs. Six of seven saved logs of half 0, from 2026-12-18 to 2026-12-20, total 694 to 793 seconds. All
  six are dropped.
- It keeps a log that was cut off. One totals 939 seconds and has no closing line.

## What it distorts

- `spec/reports/20261220-ci-first-try-third-measurement.md` gives `BrowserAppletTests` 586 seconds, from one log. The
  median of the seven is 417 seconds, so the figure is about 40% too high. Its total of 2,088 seconds is too high too.
- In the window that ends on 2026-12-29, no log of half 0 passes. Each of its targets counts as 0 seconds and drops out
  of the list of slowest targets. The share a pull request would skip comes from half 1 alone.
- "From N logs" counts the logs of whichever target comes first, so it can describe one half only.

The median share skipped, 0%, probably holds, since more than half the pull requests run everything.

## Fix

Keep a log when XCTest's `Selected tests` suite finished, not by a number of seconds. That much has one right answer.

The rest is a decision for the user, since a window can then still hold no whole log of one half:

1. Read passing jobs' logs too. Every window then has times, and they no longer compare with the older reports.
2. Print "no time" for a target that has none, and never 0 seconds.

UTERM-088 M2 plans recorded package test times with a refresh command, which may supply them instead.

## Triage on 2026-12-30

Still reproduces. The script's own `TIMED_TEST`, `test_classes`, and 900-second rule were run over the package logs in
`.build/ci-first-try-report`.

- Half 0: one whole log of 942 seconds is kept, and six whole logs of 699 to 793 seconds are dropped. The median
  `BrowserAppletTests` time of the seven is 417 seconds, against 586 in the one kept.
- Half 1: the cut-off log 156058072964 is kept at 939 seconds. The whole log 160538953030, from 2026-12-26, is dropped
  at 846 seconds.

The cause is not fixed. A full run still has two package jobs, split by the fixed `package_shard_0_targets` in the
`Makefile`. `scripts/package-test-times.txt` and `make package-test-times` now exist, but the report reads neither.

For the fix that has one answer: every whole log above holds one `Selected tests` closing line, and the cut-off ones
hold none. In half 1, `LogStoreTests` runs as a second process after the first one passes. A log cut off in that second
process still holds the first one's closing line.

No Decision Log entry or ADR was found for the open decision. UTERM-088's entries on recorded times and on reading only
full runs do not settle it. No fixture in `scripts/test-ci.sh` asserts the report's package seconds.

Recommended, not decided: read passing package jobs' logs too, as `scripts/package-test-times.py` does, and print
"no time" for a target that still has none, with no share computed as if it took 0 seconds. That measures the window's
own runs. The recorded file holds one run's times, which need not be from the window.
