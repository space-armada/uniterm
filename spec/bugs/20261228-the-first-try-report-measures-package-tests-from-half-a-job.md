# The first-try report measures package tests from half a job

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Purpose:** the report's last section says what running only the package test targets a change reaches would skip, and
which targets are slowest: the comment above that code in `main` of `scripts/ci-first-try-report.py`, and UTERM-088's
Motivation, `spec/proposals/UTERM-088-ci-runs-the-tests-a-change-can-reach.md` lines 78 to 85.
**Reach:** whoever runs `make ci-first-try-report` when `make ci-waiting-evidence` says the next measurement is due, and
whoever reads the report it feeds. The fourth measurement, `spec/reports/20261230-ci-first-try-fourth-measurement.md`,
met it: its seconds come from 1 log, and its target table lists no target of half 0.
**Estimate:** small, in `scripts/ci-first-try-report.py` and its fixture in `scripts/test-ci.sh`; no open design
decisions. "Decided 2026-12-31" retires the section, which settles the earlier ones. See "Estimate on 2026-12-31".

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

## Critique 2026-12-30

A second reading upheld the report. It ran the script's functions over the saved logs again: six whole logs of half 0
are dropped, and the cut-off log 156058072964 is kept at 939 seconds with no closing line. GitHub was not called.

One more design call: whether this section stays. The report drops every run marked as a subset, at lines 292-293 of
`scripts/ci-first-try-report.py`, and builds its list of pull requests from what is left, at lines 423-427. Since
UTERM-088, a run is unmarked only when it runs every package and UI test, per lines 1031-1032 of
`scripts/ci-select.py`. So the share is measured mostly on changes that select everything, and leans toward 0% whatever
the times are. UTERM-088, lines 576-578, expects subset runs to go unread, and does not settle this section.
`ci-select.py replay`, at line 1448, already measures the share over merged pull requests from recorded times. Retiring
the section for that command, or counting the pull requests of subset runs, belongs among the options. The triage above
also leaves open what the share and the total print when a target has no time.

The recommended option is wrong as written. Half 1's second process runs `--filter LogStoreTests`, at lines 203-205 of
the `Makefile`. That matches `WebContentProcessLogStoreTests`, which belongs to `BrowserAppletTests`, a target of half
0. A median over logs, at lines 411-413, would then mix its samples of 1 to 3 seconds with the real ones. With seven of
each, 417 seconds falls to about 197. Times have to be summed per run across both halves, as
`scripts/package-test-times.py` does. This part was traced from the code, and no passing log of half 1 is saved to
check it.

The rule for a whole log, which the triage counts as having one answer, is incomplete. The second process runs only
when the first passes. A log of half 1 whose first process failed has a closing line and no log store times, and a log
cut off in the second process also has one closing line. The safer rule is that every `Selected tests' started` has a
matching finish. Of three cut-off or partial logs checked, each shows a start, and two have no finish.

Smaller parts, each with one answer:

- `test_classes`, at line 277, misses `BrowserScriptPublicRouteTests`, which loses 6 to 9 seconds a log of half 0. It
  also merges two class names that two targets share. The module name in the log fixes both.
- "from N logs", at line 459, counts the logs of one target only.

The size is small to medium.

## Decided 2026-12-31

The user answered on 2026-12-31: the report's package section is retired. The report points to `ci-select.py replay`,
which measures the share a scoped run would skip over every merged pull request, from recorded times.

No design call is left open here. Retiring the section also removes the code behind
[the first-try report can crash when no run matches a pull request](20261228-the-first-try-report-can-crash-when-no-run-matches-a-pull-request.md).

## Estimate on 2026-12-31

Still reproduces. The script's `TIMED_TEST`, `test_classes`, and 900-second rule were run over the saved logs again.
Six whole logs of half 0 are dropped, and the cut-off log 156058072964 is kept. GitHub was not called.

The fix removes the last block of `main`, `package_logs`, and what only that block uses: `list_pulls`,
`pulls_of_run`, `test_classes`, `TIMED_TEST`, `BUILD_WIDE`, and the `glob` import. The docstring's lines about pull
requests go too. In its place the report prints one line that names `python3 scripts/ci-select.py replay`.

`package_targets`, `reach_of`, and `PACKAGE` stay. `scripts/ci-select.py` and `scripts/check-helper-launches.py` load
them from this script.

The list of slowest test targets and their failed tests goes with the section. `replay` prints neither.

In `scripts/test-ci.sh`, the `report:` fixture drops its pull request answers. `expect_report` asserts the line that
names `replay`, and that no package test seconds print.

## Fix note, 2026-12-31

`scripts/ci-first-try-report.py` no longer has a package section. It reads no pull requests and prints no package test
seconds. It ends with a line that names `python3 scripts/ci-select.py replay`, which reads recent merged pull requests,
70 by default. Its figure is therefore not one for the report's window.

The list of slowest test targets and the failed tests per target went with the section.
`scripts/package-test-times.txt` holds per-target seconds from one run. Nothing replaces the failed tests per target.

In `scripts/test-ci.sh`, the `report:` fixture no longer answers pull request reads, so a report that made one would
fail it. It asserts the `replay` line and that the section's heading is absent. Its pull request matching cases came with
[the CI first-try report leaves out unmerged pull requests](20261226-the-ci-first-try-report-leaves-out-unmerged-pull-requests.md).
They were dropped because the behavior they covered is retired.
