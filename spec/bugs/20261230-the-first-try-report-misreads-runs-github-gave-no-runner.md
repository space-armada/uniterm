# The first-try report counts a missing runner as a failed or flaky first try

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Purpose:** say how often a pull request's first CI attempt fails and which tests fail, per the docstring of
`scripts/ci-first-try-report.py` at lines 2 to 15 and the `ci-first-try-report` target in the `Makefile` at line 658.
"Queue Rows That Wait on CI" in `CLAUDE.md`, line 243, counts runs toward the next measurement, and "Landing
Branches", line 264, waits for first tries to pass reliably.
**Reach:** whoever runs `make ci-first-try-report` when `make ci-waiting-evidence` says the next measurement is due,
and whoever reads the report it feeds. GitHub's hosted macOS pool produces the runs behind items 1 to 3, and GetMac
jobs come from the `ci/getmac` label or attempt 5, per `.github/workflows/ci.yml` line 206. Any test that passes its
time allowance or ends its process produces item 4. See "Triage on 2026-12-31".
**Estimate:** medium, in `scripts/ci-first-try-report.py` and its fixture in `scripts/test-ci.sh`; needs-design. A second
reading disputed one choice, naming the running test for any job that was cut off, which blames an innocent test and
changes what the nightly job records. One branch also waits on a fact from GitHub. See "Estimate on 2026-12-31" and
"Critique 2026-12-31".

Items 1 to 3 share a cause: the report misreads a run in which GitHub supplied no runner. Item 4 does not share it. It
is filed here because one reader fixes all four in the same script.

## Observed

The window is 2026-12-21 05:44:40 UTC to 2026-12-30 15:18:30 UTC. The
[fourth measurement](../reports/20261230-ci-first-try-fourth-measurement.md) holds the full sorting.

1. It prints "first try failed: 41 of 47 (87%)". In 30 of the 41, a job got no runner and no job that ran failed. It
   prints "proven flake, the same commit passed on a rerun: 24". 23 of the 24 are such runs, and 1 is a test.
2. It leaves out 19 more runs whose first try got no runner. All 19 ran their tests on a later attempt. 12 ended green
   and 7 failed. So the command counts 47 runs where `make ci-waiting-evidence` counted 61 from the same start.
3. It prints 8,121 macOS runner minutes. 2,111 of them belong to 122 jobs that no runner took. It leaves out the 722
   minutes of 36 GetMac jobs, so 2 of the 6 runs that passed first try count as about 0 macOS minutes.
4. A test that fails by passing its time allowance, or by ending the test process, is missing from the failing tests.
   `DataViewerUITests.testTheTabKeysAddSelectCloseAndReopenTabs` in job 156585186766 is one. The WebKit allocator crash
   under `BrowserFullscreenTests` in job 158311343386 is the other.

## Cause

Line numbers are in `scripts/ci-first-try-report.py`. The causes were read from the code.

1. A job no runner took ends `cancelled`, which `FAILED` at line 32 leaves out. The `ci` job then ends `failure`, and
   `first_failed` at lines 289 to 290 counts any job, `ci` included. Lines 377 to 378 call any such run that later
   passed a proven flake.
2. Line 285 keeps a run only when attempt 1 lists an `app` job. Line 195 has already dropped skipped jobs. When no
   runner takes `swiftpm` or `ghostty-offline`, `app` is listed as skipped. The comment at line 284 means this filter
   for runs that changed only documents.
3. Lines 199 to 200 give every completed job its start-to-end minutes, so a job that waited 15 minutes for a runner
   counts 15. Line 200 also calls a job macOS only when a label holds `macos`. The GetMac label is `getmac-tahoe-rc`.
   Lines 306, 320, and 324 to 328 add those minutes up.
4. `FAILED_TEST` at line 38 matches a `Test Case ... failed` line or an `error: -[...]` line. In job 156585186766, the
   test's own line reads `passed (60.440 seconds)`, and only xcodebuild's `Failing tests:` list names it. A process that
   dies prints neither line for the test it was running.

## Repro

Run, with the sandbox off:

```sh
make ci-first-try-report SINCE=2026-12-21T05:44:40Z UNTIL=2026-12-30T15:18:30Z
```

The measurement ran it without `UNTIL`, at that end time. The run was not repeated with `UNTIL`.

The runs were then sorted by a one-off script that is not kept. For each job of an attempt that did not pass, other than
`ci`, it read the job's annotations:

```sh
gh api repos/space-armada/uniterm/check-runs/<job>/annotations --jq '.[].message'
```

A job got no runner when a message says it "was not acquired by Runner". It failed when it ended `failure` or
`timed_out`. A newer push shows as "Canceling since a higher priority waiting request". Example: job 157158809162, `app
(2)` of attempt 1 of run 50911897919, ended `cancelled` with no runner and no steps, and carries the first message.

For item 4, the script's `failing_tests` was run on the two jobs' saved logs and returned nothing for either. Expected:
each names its test. For items 1 to 3, expected: a run or a job that got no runner is not reported as a test failure, a
flake, or time on a machine, and its run is not dropped.

No fixture test was written or run.

## Fix

These have one correct answer:

- Tell a job no runner took from any other. `scripts/ci-rerun-unstarted.sh` already does: `cancelled`, no runner, no
  steps, and the "was not acquired by Runner" annotation.
- Never count such a run as a failed first try on the strength of the `ci` job alone, or as a proven flake. A first
  try that also had a real failure stays failed.
- Keep a run whose attempt 1 skipped its test jobs for lack of a runner. A run that changed only documents stays out.
- Leave jobs no runner took out of every minute total and timing.
- Count GetMac jobs as macOS.
- Name the tests in xcodebuild's `Failing tests:` list. For a process that died, name the test it was running, or say
  that a job's failure names no test.

One design call is open: how the report shows a first try that lost a job to no runner, with no job that ran and failed.

- **Its own bucket, beside failed and passed.** The three add up to every run, so a reader sees how often the runner
  supply decided the first try. The failure rate then reads as a floor.
- **Left out of the rate, with its count shown.** The rate covers only first tries that could be judged. Here that would
  leave a small sample, since 49 of 66 runs would drop out of it.

Each item needs a fixture case in `scripts/test-ci.sh`, beside the existing `report:` cases.

[UTERM-088](../proposals/UTERM-088-ci-runs-the-tests-a-change-can-reach.md) changes this script too, since it makes
the report read only full runs. This fix should land with or after that work.
That change to the report is in the tree, at lines 290 to 293.

Two other open bugs are in the same script:
[package tests from half a job](20261228-the-first-try-report-measures-package-tests-from-half-a-job.md) and
[a crash when no run matches a pull request](20261228-the-first-try-report-can-crash-when-no-run-matches-a-pull-request.md).

## Workarounds

Sort the runs by annotation by hand, as under Repro, and read the failed jobs' logs for the tests. Remove this once the
report does both.

## Triage on 2026-12-31

Still reproduces. The script has not changed in any of these four places. The cause of the shortage is GitHub's, and
"Rerun CI jobs that GitHub cancelled for lack of a runner" reruns such a job but leaves attempt 1 as it was. UTERM-088
starts fewer jobs, and its lines 402 to 405 still expect jobs with no runner. GitHub was not called.

A probe loaded the script and read the saved answers under `.build/ci-first-try-report`, for runs whose first job
started inside the measured window:

- 47 runs pass the `app` filter. 33 of them have `ci` as the only failed job of attempt 1, which is the 30 with no runner
  and the 3 cancelled by a push.
- 19 runs that the filter drops lost a job of attempt 1 to a missing runner and ran `app` later.
- The kept runs hold 36 GetMac jobs of 722 minutes. Their `macos` jobs that were cancelled with no runner and no steps
  number 135, of 2,152 minutes. That count includes jobs a push cancelled, which the report's 122 leaves out.
- `failing_tests` returns nothing for the saved logs of jobs 156585186766 and 158311343386. The first log names its test
  under `Failing tests:`. In the second, one `Test Case` started and never finished.

A run of `main` over made-up answers printed "first try failed: 1 of 1" and "proven flake" for a run whose only missing
result was a job with no runner. It dropped a run whose `swiftpm` got no runner.

Line numbers under "Cause" are from before "Run the package tests a source change can reach, and split jobs by time".
Today `FAILED` is at line 35, `FAILED_TEST` at 41, the minutes at 202 and 203, the `app` filter at 291, `first_failed`
at 297 and 298, the sums at 314 to 338, and "proven flake" at 387 and 388.

Three points for whoever fixes it:

- Lines 292 and 293 read the `subset` mark from attempt 1 only. A skipped `app` job carries no mark, so a run kept for
  item 2 must take its mark from a later attempt. A run that never reached its test jobs shows neither.
- Only full runs are measured since UTERM-088, so the next window fills more slowly and holds changes that run
  everything. The question in
  [package tests from half a job](20261228-the-first-try-report-measures-package-tests-from-half-a-job.md), whether the
  package section stays, does not bear on these four items.
- The `ci` job also counts a first try that a newer push cancelled, with no job failed and no runner missing. The fourth
  measurement holds 3. Lines 297 and 298 are the same cause, and the choice under "Fix" should say where they show.

No Decision Log entry, ADR, or test was found that settles the open decision or asserts the present counts. The `report:`
fixture in `scripts/test-ci.sh`, from line 5050, checks no first-try count. "Flaky Tests" in `CLAUDE.md`, line 213,
treats a job that got no runner as one that never ran. That supports not counting it as a flake, and does not say how
the report shows it.

Recommended, not decided: its own bucket. It accounts for every run, and it shows how much the runner supply decided.
For a process that died, name the test that started and never finished, and say the job names no test only when there
is none.

## Critique 2026-12-31

A second reading upheld the report. It checked the counts from the saved answers: 33 kept runs with `ci` as the only
failed job, 19 runs dropped, and `failing_tests` empty for both logs. GitHub was not called. The annotations are not in
the saved answers, so the split of 30 and 3, and the 122 jobs, rest on the fourth measurement's report.

The four items have two causes. Items 1 to 3 share the missing runner, apart from the GetMac label in item 3, at line
203, which is separate. Item 4 is a bug of its own.

Only the display of item 1 waits on the user. On its options:

- "Left out of the rate", as written, is biased. It drops the runs that lost a runner and had no failure, and keeps the
  2 that also had one. That gives 8 failed of 14, against 6 of 12 when every job got a runner, per lines 94-99 and
  145-155 of the fourth measurement.
- The critic recommends that report's four rows: passed, no runner, ran and failed, and cancelled by a push. The 6 of 12
  can print beside them.

These have one answer and need no decision:

- Item 2, with the `subset` mark read from any attempt.
- The minute totals and the GetMac label of item 3.
- Item 4: read `Failing tests:`, and then the test that started and never finished. `skipped` has to count as finished,
  or the crashed log yields 15 names where it should yield 1.
- That a run of item 1 is never a "proven flake".

Two cases the triage above leaves out, each with one answer:

- A job that hits its time limit also ends as `cancelled`, on a runner and with steps. `spec/flaky-tests.md`, lines
  532-537, and run 48966876233 in `spec/reports/20261217-uterm-060-m7-evidence-at-time-limit.md`, lines 118-120, show
  it. `FAILED`, at line 35, misses it, so today only the `ci` job counts such a run. Ignoring `ci` without handling it
  would turn a real failure into no failure. It counts as ran and failed.
- A run whose test jobs never started on any attempt cannot be told full from subset by a job's name.
  `scripts/ci-waiting-evidence.sh` leaves such runs out, through `ran_tests`, and the report follows it.

More places a fix touches:

- Lines 302 and 311 print "failed, then passed on a rerun" from `run_attempt` alone, so they repeat item 1's error.
- Line 338 divides by `total`, which can be 0 once the lost jobs are taken out.
- "Every timing" is too broad for line 331. First start to green is elapsed time, and the report says at line 271 that
  it includes the wait for a runner.

The size stays medium.

## Decided 2026-12-31

The user answered on 2026-12-31: first tries are split into four rows, which are passed, no runner, ran and failed, and
cancelled by a push. The rate of real failures prints beside them. A run that only lost a runner is never a failed
first try or a proven flake.

No design call is left open here.

## Estimate on 2026-12-31

Still reproduces. A fake `gh` answered with two runs. A run whose only lost job got no runner printed as a failed first
try and a proven flake. A run whose `swiftpm` got no runner was dropped. A GetMac job was left out of the macOS minutes,
and the lost job was counted in them. `failing_tests` still returns nothing for the two saved logs. GitHub was not
called.

The fix is judged against the script after
[the package section](20261228-the-first-try-report-measures-package-tests-from-half-a-job.md) is removed. All four
items' parts survive that removal, since none is in the removed code. The two fixes meet in two places: the loop over
failed jobs, which fills `package_logs`, and the `report:` fixture. `scripts/ci-nightly.py`, `scripts/ci-select.py`, and
`scripts/check-helper-launches.py` load this script. Only the nightly job uses `failing_tests`.

How each choice that "Decided 2026-12-31" does not name is settled:

- The rate of real failures is taken over the first tries that could be judged: passed, or ran and failed with every job
  on a runner. It was 6 of 12. The share over all runs is already the percentage on the "ran and failed" row. "Critique
  2026-12-31" shows that dropping only the runs with no failure is biased.
- A run goes in the first row that fits: ran and failed, then no runner, then cancelled by a push. This matches the
  fourth measurement's table.
- A first try that fits none of the four rows, such as one cancelled by hand, is counted on a line of its own, printed
  only when it is not zero. Putting it in one of the four would report something that did not happen.
- A run whose test jobs never started on any attempt is left out, with its count printed.
- A job that no runner took, or that a push cancelled before it got one, used no machine. It stays out of the minute
  totals. A rerun in which only `ci` got a runner stays out of the rerun timings. First start to green stays elapsed
  time.
- A test counts as started and never finished when its name has a start line and no passed, failed, or skipped line.
  Matching by count is wrong: in job 156585186766, `testThreeTabsSaveTheListAndOneTabSavesTheSingleForm` started twice,
  across a restart, and passed once.
- That name is used for any job that was cut off, a time limit included, as under "Fix". The nightly job then records
  the test where it records the job's name today.

One fact to check first when building, with the sandbox off: the annotation text of a job cancelled at its time limit.
Job 155433294907, the `changes` job of run 50380972893, is one. A push also cancels a job that has a runner and steps,
so the report has to match the time limit's own message, and nothing in the repo records it. Run 48966876233, which the critique
also cites, is no example: the saved listing shows its `app (0)` job ending `failure`, at a step's time limit.

The `report:` fixture needs a route for `check-runs/<job>/annotations`, jobs answered per attempt, and `runner_id` and
`steps` on its jobs.

## Critique 2026-12-31

A second reading of the script and the saved answers upheld the report. It did not call GitHub. It disputed one of
the eight choices in "Estimate on 2026-12-31", so the fix was not built in the sweep that found it.

The disputed choice: naming the test that was running for any job that was cut off, a time limit included. The "Fix"
section says that only for a process that died. The wider rule names an innocent test. Saved log 150608673608 is run
48966876233, `app (0)`, which ended as a failure with "The action 'Shard 0 of 3' has timed out after 38 minutes". Its
one test that started and did not finish is `ImageViewerUITests/testTheImageViewerMenuStepsAndTogglesTheSlideshow`.
The shard ran out of time on a cold GhosttyKit build, and the test did nothing wrong.

It also goes against text on record. `spec/flaky-tests.md`, in the entry for a UI shard cut off by its 38-minute step,
says "a step timeout names no test, so it has no Count line". `scripts/ci-nightly.py`, line 239, has a section for
"Jobs that failed with no test named, or did not finish". In the nightly job the wider rule is worse than in the
report: lines 319-322 add the job's name only when no test is named, so the shard's name would leave the issue, and
line 328 would carry the innocent test forward until a fix or a flaky-test entry clears it.

The narrower rule the critique gives:

- Name the tests in xcodebuild's `Failing tests:` list.
- Name the unfinished test only when its process died or it passed the limit for one test. Logs 158311343386, a WebKit
  crash, and 156058072964, past the 120 s package limit, are such cases.
- Name no test when a whole step, shard, or job was cut off or cancelled. The nightly job then still records the job's
  name. Two of the texts are in the repo: "has timed out after N minutes" in the saved log, and "reached its deadline"
  at `scripts/run-ui-tests.sh`, line 307. A cancelled job is told by its conclusion, which `failing_tests` does not
  receive today.

For a crash the nightly job then lists the test in place of the job, which is what item 4 expects. It needs a nightly
fixture for a crash and one for a cut-off shard, since every nightly case shares one `log.txt` today.

One branch waits on a fact from GitHub: the annotation text of a job that hit its time limit, which tells it from a
push that cancelled it. A fixture written around a guessed message proves only the guess. Little depends on it. Of 21
saved jobs cancelled with a runner and steps, only 155433294907 is known to have hit a job limit, and its run changed
only a bug file. One read-only call settles it. Without that call the branch is left out, such a run shows on the
line for a first try in none of the four rows, and that part stays open.

The other choices stand, with these requirements.

- The rate of real failures is 6 of 12, as "Decided 2026-12-31" and the critique it answers say. Its line states its
  denominator, such as "of the 12 first tries where every job got a runner", or 8 failures in a row and 6 in the rate
  look like a mistake. The old "first try failed" percentages do not compare with it.
- The line for a first try in none of the four rows also takes a run where only `ci` itself failed with no other job
  unpassed. Such a run must not land in "passed".
- The count of runs left out says "its test jobs never started", not "no runner", and does not mix in runs that
  changed only documents.
- Skipped counts as finished, which agrees with `20261228-a-skipped-test-resets-a-flaky-test-streak.md`. Tests match
  by name.
- Lines 303, 310, 311, and 385-396 change together, so that "proven flake" and "passed on a rerun" cover only first
  tries that ran and failed. Line 338 needs a guard against a total of zero.
- The best check of the whole fix is the fourth window again, which should print 6, 49, 8, and 3 of 66, and 6 of 12.
  It needs GitHub.

## Decided 2026-12-31, on naming a test

The user answered on 2026-12-31: a test is named only for its own failure. That is a test in xcodebuild's
`Failing tests:` list, one whose process died, or one that passed the limit for one test. When a whole step, shard,
or job is cut off or cancelled, no test is named, and the nightly job keeps recording the job's name.

## Decided 2026-12-31, on the annotation text

The user answered on 2026-12-31: the text GitHub attaches to a job that hit its time limit is read from GitHub with
one read-only call, and the fixture is written around it. No design call is left open.

## The annotation text, read 2026-12-31

`gh api repos/space-armada/uniterm/check-runs/155433294907/annotations` gave two annotations, both at level `failure`
with path `.github` and an empty title:

```text
The job has exceeded the maximum execution time of 5m0s
The operation was canceled.
```

So a job that hit its time limit carries a message that starts "The job has exceeded the maximum execution time of".
The duration at its end varies with the job's limit. "The operation was canceled." alone does not tell the two apart,
since this job carries it too.

## Fix note, 2026-12-31

`scripts/ci-first-try-report.py` holds the fix, and `scripts/test-ci.sh` its fixtures. `scripts/ci-nightly.py` is
unchanged, since it loads `failing_tests` from the report.

What `make ci-first-try-report` shows now:

- First tries in four rows: passed, no runner, ran and failed, and cancelled by a push. A fifth line, for a first try in
  none of them, prints only when it is not zero.
- The real failure rate, over the first tries that passed, or failed with every job on a runner.
- A run whose test jobs ran only on a rerun is kept. A run whose test jobs never started is counted on its own line.
- A job that got no runner is in no minute total, a GetMac job counts as macOS, and a job past its time limit counts as
  failed.

In the report and in the nightly issue, a test in xcodebuild's `Failing tests:` list, past the limit for one test, or
running when its test process died is now named. In the nightly issue it takes the place of the job's name. A job cut off
or cancelled as a whole still names no test. A death by SIGINT or SIGTERM is read as a cut-off.

The report was run only against fixtures and the four saved logs, which name the expected tests. The fourth window was
not measured again, so its expected counts of 6, 49, 8, and 3 of 66, and 6 of 12, are not checked against GitHub.
