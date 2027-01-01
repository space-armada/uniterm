# The first-try report can crash when no run matches a pull request

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Purpose:** estimate how much package test time a run of only the reachable test targets would skip, per the comment at
line 398 of `scripts/ci-first-try-report.py` and "Package test selection" in
[UTERM-088](../proposals/UTERM-088-ci-runs-the-tests-a-change-can-reach.md), line 78, which starts from what the report
measured.
**Reach:** none; the paths traced are under "Who hits it" and "Reach trace".

## Observed

`main` in `scripts/ci-first-try-report.py` takes `statistics.median` of the share each pull request would skip,
whenever it has package test times. With no matched pull request the list is empty, and `statistics.median` raises
`StatisticsError`. The report ends in a traceback, after most of its lines are printed.

## Who hits it

Nobody so far. It takes a window with package times in which every run comes from a deleted fork, or has no pull request.

## Reach trace

Traced on 2026-12-30. The crash needs both of these:

- A failed `package` job in the window whose log times more than 900 seconds of known test classes, at lines 410 to 414.
- No run in the window matches a pull request, so `pulls` and `skipped` are empty, at lines 423 to 461.

`pulls_of_run`, at lines 158 to 179, returns nothing when GitHub gives no head repository, or when no pull request has
the run's head repository and branch and was open when the run was created. `ci.yml` starts `pull_request` runs only for
an open pull request. "Count unmerged pull requests in the first-try report" closed the other way to match nothing,
which was a pull request that was open or closed unmerged. A deleted fork is still unmatched.

The saved pull request lists in `.build/ci-first-try-report` show that nearly every pull request since #170 comes from
one fork, 169 of 173. Deleting that fork would leave their runs unmatched. Nothing shows that anyone does or plans to.
The triage of the unmerged pull requests bug found no unmatched run in four windows, on 2026-12-29.

## Repro

A fake `gh` answered with one run whose `head_repository` is null, a failed `package (0)` job, a log with one
`PathNamesTests` test of 1000 seconds, and an empty pull request list. The report printed through "median package test
seconds on CI, from 1 logs: 1000", then raised `StatisticsError: no median for empty data`. The count of build-wide pull
requests and the list of slowest targets were lost.

## Fix

Print the line only when a pull request matched. The fixtures in `scripts/test-ci.sh` can drive it.

## Note, 2026-12-31

The user chose on 2026-12-31 to retire the report's package section, in
[the first-try report measures package tests from half a job](20261228-the-first-try-report-measures-package-tests-from-half-a-job.md).
The crash is in that section, so retiring it removes this fault too.

## Triage on 2026-12-31

Not reachable. The fault is still in the code. A fake `gh`, with one run of a deleted fork, a 1,000 second package log,
and no pull requests, ended the report in `StatisticsError` at line 462 of `scripts/ci-first-try-report.py`.

The list is empty only when every run in the window matches no pull request. The saved pull request lists show 318 of
342 from one fork, and every one outside it is #320 or older. Nothing shows that the fork is being deleted, so the reach
stays none.

The note above holds. The crash line is inside the last block of `main`, which "Estimate on 2026-12-31" in the package
section's bug removes. That fix is not built.

## Fix note, 2026-12-31

The report's package section, which held the crashing line, is retired from `scripts/ci-first-try-report.py`. The
Repro's answers, a run of a deleted fork, a failed `package (0)` job with a 1000 s test, and no pull requests, now end
the report with exit status 0. The report prints no package test seconds, and names `python3 scripts/ci-select.py replay`.
