# A VM run lists crash reports from hours before it started

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Estimate:** small to medium; no open design decisions, see "Decided 2026-12-31". The check of how macOS counts
its limit comes first, in the VM.
**Purpose:** a VM run copies back the crash reports written since it started, so that a crash of uniterm fails the run
and a crash of another process is read and judged, per "UI Runs and Other Apps" and "Where UI Tests Run" in
`CLAUDE.md`, and the marker in `scripts/ui-test-vm-guest.sh:69-99`.
**Reach:** anyone who runs a `make` target in the VM and reads the crash reports the run names. Three runs in a row on
2026-12-30 listed the same two reports. A later package test run the same day listed
`ImageDecoderHelper-2026-12-30-141539.000.ips`, captured about 12 hours before it. The script is unchanged since, and
the VM `uniterm-ui` still showed the moved file times when read on 2026-12-30.
**Observed:** 2026-12-30

## Observed

A run in the VM `uniterm-ui` ends by listing the crash reports "written since the marker". On 2026-12-30, three runs
of `scripts/run-ui-tests-in-vm.sh test-ci fmt-check lint` each listed these two:

- `xctest-2026-12-30-161128.ips`, whose `captureTime` is `2026-12-30 16:11:28 +0000`
- `xctest-2026-12-30-185655.ips`, whose `captureTime` is `2026-12-30 18:56:55 +0000`

The runs started at about 22:04 UTC on 2026-12-30, about 00:30 UTC on 2026-12-31, and about 02:25 UTC on 2026-12-31.
So each report was captured hours before the run that called it new. The first of the three runs also listed
`xctest-2026-12-30-220449.ips`, which fits its own time. The two later runs listed no report of their own, though
`make test-ci` aborts stand-in processes named `xctest` on every run.

Both reports are from `make test-ci`'s watchdog fixtures: a process at `/private/var/folders/*/xctest`, ended by
`SIGABRT`. Neither names uniterm, so no run failed for them.

## Cause

macOS changes old reports after they are written, which moves their modification time. `scripts/ui-test-vm-guest.sh:95`
selects with `find -newer "$marker"`, which reads that time. The VM's clock was not at fault: it matched the host's.

Read in `uniterm-ui` at 07:54 UTC on 2026-12-31, with `stat` on each report:

| Report                                        | Birth time          | Modification time   |
|-----------------------------------------------|---------------------|---------------------|
| `xctest-2026-12-30-161128.ips`                | 2026-12-30 16:11:28 | 2026-12-31 05:38:16 |
| `xctest-2026-12-30-185655.ips`                | 2026-12-30 18:56:55 | 2026-12-31 05:38:07 |
| `ImageDecoderHelper-2026-12-30-141539.000.ips` | 2026-12-30 14:15:39 | 2026-12-31 05:51:02 |

The birth time stayed with the first write, and `captureTime` inside each file is unchanged.

The VM's log shows one trigger. At 05:38:07 `ReportCrash` handled an `xctest` crash and logged
`client log create type 309 result FAILED: Log limit exceeded`. No report was written for that crash, and the older
`xctest` report changed in that second. A second `xctest` crash at 05:38:16 matches the other one. So past its limit
macOS writes no report for a repeat of a known crash signature. That explains the later runs that listed no report of
their own. What macOS changes in the old file was not read. The `ImageDecoderHelper` change at 05:51:02 came in the
same second as a new report for that process, so the limit does not explain every change.

Read in the log of the host, on macOS 27.0, and not in the VM:

- The limit is 25 reports for each process name and report type. `Retired` does not count.
- The count is not read from the folder again at each crash. A new helper process, as after a boot, counts the files
  that are left.
- Past 25, a crash with a new signature can replace a duplicate, and repeats of a known signature are dropped.

## Check of the limit

Run in `uniterm-ui2`, macOS 26.6.2, on 2026-12-31, by aborting ad hoc signed copies of `sleep` named `xctest` and
`ImageDecoderHelper`.

| Boot and state                             | Abort                     | Log of `osanalyticshelper`                     |
|--------------------------------------------|---------------------------|------------------------------------------------|
| First, 24 active `xctest` reports          | `xctest`                  | Saved, "25 of max 25"                          |
| First, 25 active                           | `xctest`                  | "not saved because the limit of 25 logs has been reached" |
| First, after moving every active report    | `xctest`                  | Saved, "1 of max 25"                           |
| Second, fresh, after the same move         | `xctest`, twice           | Saved, "1 of max 25" and "2 of max 25"         |

So moving the reports out clears the limit. In this VM it did so even without a new boot, with the same helper process,
which differs from what the host's log suggested.

The moved reports went to `~/uniterm-limit-check-kept` in the VM, and were moved back after each boot's check. No report
was deleted. The check's own six reports stay in the VM's reports folder.

## Repro

A read of the VM's report folder shows it, with no file edited:

```sh
scripts/run-ui-tests-in-vm.sh help 'PROBE:=$(info $(shell find $$HOME/Library/Logs/DiagnosticReports -name "*.ips" -exec stat -f "%Sm %SB %N" {} +))'
```

Expected: a run lists only reports of crashes after it started. Actual: it lists any report whose modification time
moved, including ones captured hours earlier.

## Fix

Find the cause first. Print each report's modification time and the marker's in one run. If macOS rewrites old
reports, compare each report's `captureTime` with the run's start, and not the file's time. If the clock is at fault,
the marker cannot be trusted either, and the run needs another way to tell its own reports.

The risk it carries: a report that names uniterm would fail every later VM run that lists it again, though uniterm
did not crash in that run. And a run whose own reports are missing from the list would pass over a real crash.

## Triage notes

The `captureTime` comparison above is recorded in this file. It cites no answer from the user, and who made it is not
confirmed. No Decision Log entry under `spec/proposals/`, no ADR, and no fixture in `scripts/test-ci.sh` settles either
decision below.

1. Which time says a report is the run's own. Recorded: `captureTime`, which reads what the report says about the
   crash, and must still list a report it cannot parse. The other choice is the birth time, `find -newerBm`, which is a
   one-line change that rests on macOS keeping that time.
2. A crash past macOS's limit. Selecting by either time drops the touched old report, which today is the only trace
   such a crash leaves. A uniterm crash past the limit would then pass the run. The candidates:
   - Move the VM's old reports aside before the marker, and also select as in 1. This is the recommendation, on the
     condition that the limit counts the reports in the folder. That is not checked, and is the first thing to check.
   - Select as in 1, and name each older report that changed during the run as a sign of an unreported crash. The
     wording a user reads is part of this call.
   - Select as in 1 only, which leaves such a crash unseen.

The fix would touch `scripts/ui-test-vm-guest.sh`, a fixture in `scripts/test-ci.sh`, and for a warning
`scripts/run-ui-tests-in-vm.sh`.

## Critique 2026-12-31

A second reading upheld the report, by reading the scripts, the workflow, the docs, and the host's report folder.
Nothing inside the VM was checked, the "Log limit exceeded" line included. It found no further design call, and sizes
the fix as medium at most.

The host's own marker cannot correct the selection. Line 97 of `scripts/ui-test-vm-guest.sh` copies with plain `cp`, so
each copy gets a new time and passes `reports_since`, at line 70 of `scripts/report-crash-reports.py`.

On the first decision, the critic recommends the birth time. In the host's report folder, 255 of 1,204 reports had a
moved modification time, and all 255 kept a birth time that matches their file name. `captureTime` needs a parser and
an answer for a report that cannot be read. When it is chosen, the fixture covers such a report.

On the second, moving the old reports aside still ranks first, and still rests on how macOS counts. The host's folder
points to a count for each process in the active folder: ten process names sit at 25 to 29 active reports, `Retired`
holds 232 for `xctest` alone, and the 12 latest moved reports had no new report for their process within 5 seconds.
That is a correlation and no proof. It is checked in the VM first. The place the reports move to has to be outside
`DiagnosticReports`, since line 95 searches its subfolders too.

The rule that a VM run fails when a report names uniterm can pass a crash today, in principle. Lines 187-203 of
`scripts/run-ui-tests-in-vm.sh` fail on a copied report only. A crash with no report, and with no old uniterm report
touched, passes when the tests pass. Nobody has shown it happen. When the limit is for each process, uniterm needs
about 25 kept reports first, and the VM's count was not read.

Today a touched old uniterm report fails the run by accident. Selecting by either time alone takes that away, and
leaves the rule weaker than it is now. So the two decisions land together. When the choice is to select by time only,
the gap is filed as a bug of its own.

`.github/workflows/ci.yml`, line 369, and the CI shard's call of `reports_since` also select by modification time.
Whether CI machines keep old reports was not checked.

## Decided 2026-12-31

The user answered on 2026-12-31: before a run, the VM's old reports move out of the reports folder, so macOS's limit is
not reached and a new crash gets a report. The run then picks its reports by creation time. How macOS counts its limit
is checked first, in the VM.

No design call is left open here.

## Triage 2026-12-31

The selection still reads the modification time, at `scripts/ui-test-vm-guest.sh:95`, and nothing moves old reports.
No fixture in `scripts/test-ci.sh` covers the selection. Reproduced on the host with `/usr/bin/find` on scratch files:
a file born before the marker and touched after it is listed by `-newer`, and not by `-newerBm`. No VM was started, so
how macOS counts its limit is still not checked. If the check shows that moving the reports does not clear the limit,
the reason for the decision is wrong, and the question goes back to the user.

The fix touches:

- `scripts/ui-test-vm-guest.sh`, to move the old reports before the marker and to select by birth time.
- A new helper script for those two steps, as `scripts/ui-test-vm-clean-builds.sh` is one. The guest's paths are fixed,
  so a fixture cannot run it whole. The new script also goes in the list at `scripts/ci-select.py:54-61`.
- `scripts/test-ci.sh`, with a fixture in the part that runs only on macOS, since it rests on birth times.
- `README.md`, where it says what a VM run does to keep its reports and its disk.

The moved reports are kept, in a folder outside `DiagnosticReports`, subfolders included. A move that fails fails the
run, as an unreadable report does at `scripts/run-ui-tests-in-vm.sh`, since the run could then miss a crash.

## Fix note 2026-12-31

A `test-package-select` run in `uniterm-ui` printed where it moved the old reports and ran its test. A `test-ci` run
there then listed only the three `xctest` reports of its own stand-in aborts.

`scripts/ui-test-vm-crash-reports.sh` is new. Before `make`, `scripts/ui-test-vm-guest.sh` has it move the reports at the
top of the VM's reports folder into a new folder under `~/uniterm-old-crash-reports`, and after `make` it copies the
reports created since the marker. `scripts/test-ci.sh` holds the fixture, `scripts/ci-select.py` lists the script, and
`README.md` says what a run does.

A VM run now lists only the reports of crashes since it started, prints where it moved the old ones, and fails before
`make` when one cannot be moved. `reports_since` in `scripts/report-crash-reports.py` and `.github/workflows/ci.yml`
still select by modification time.
