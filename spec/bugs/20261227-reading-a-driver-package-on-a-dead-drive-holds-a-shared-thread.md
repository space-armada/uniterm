# Reading a driver's package on a dead drive holds one of Swift's shared threads

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Observed:** 2026-12-27
**Estimate:** medium
**Purpose:** Run reads a driver's package once, off the main thread, verifies a copy of it, and starts that copy, per
`docs/scripting.md:507-521`
**Reach:** a user whose pane declares a driver package, or a script package's interpreter, on a network drive that
stopped answering, and who presses Run or Restart on the pane's strip. A layout names the package
(`docs/scripting.md:514`), and the user types the interpreter's path (`docs/scripting.md:582`). Traced through the code

## Observed

A driver's declaration names a package folder on a network drive that stopped answering. Pressing Run leaves the pane
verifying until the drive answers, and uniterm's thread for the read is one of Swift's shared ones. Enough such reads
would stall unrelated work across the app. The limits on viewers' reads do not cover it, since no viewer reads it.

## Cause

`verifyDriverPackage(for:in:proceed:)` in
`Packages/UnitermKit/Sources/WindowKit/MainWindowController+ExecPackage.swift` runs the check in `Task.detached`. There,
`DriverPackageVerifier.verify` resolves the path and `PackageSource.read` reads every file of the folder, through the
opens and reads in `ControllerPackage/PackageFiles.swift`. None goes through a lookup helper, and nothing limits how
many run.

Controller packages and declared script files are read by the `uniterm` command in its own process, with the same
functions and with `ControllerPackage/DeclaredFile.swift`. A dead drive holds that command, and no thread of the app.

The check of an interpreter entry has the same hole. `interpreterProblem()` in the same file calls `stat` and
`access` on the path the user chose, from another `Task.detached` in `MainWindowController+Exec.swift`.

## Is it a bug?

Yes, a narrow one. P2 of `spec/adr/ADR-07-failure-isolation.md` says work that can stop answering runs where its failure
can be contained. P1 says one part's failure never ends another part. A driver's stuck read can stop other parts'
background work. No C1 carve-out is stated for it. The choice to leave this read out of the viewers' turns is recorded
in UTERM-089 as a run's best guess, which the user has not ruled on. The same proposal calls the read a bug.
UTERM-091 lists it among the calls that move into a helper.

The case that it is harmless is strong for one read. One stuck read holds one thread, and the app goes on. Only the
user's Run or Restart starts a read, and a pane that is verifying takes no second one. It takes as many presses as the
machine has cores, on different panes or after a new declaration, to use up the threads. That case fails only there:
closing a pane does not end its read, so the stuck threads add up until the drive answers.

The stall is also narrower than first filed. In the run below, work at the default priority stopped. Work started at
user-initiated or utility priority still ran. By the code, default priority work includes a script caller's sandbox
check, a clipboard read for a script, and the trust store reads. Those callers were not run.

One stuck read on SMB also keeps uniterm from quitting. That is
[its own bug](20261228-uniterm-cannot-finish-quitting-while-a-read-is-stuck-on-smb.md).

## Repro

The pool stall was run on 2026-12-29 in the test VM, with a temporary package test that was removed afterwards. It
called `DriverPackageVerifier.verify` from `Task.detached`, as the window does, with a path reader that blocked in place
of a dead drive. It then started one more detached task and waited 3 seconds for it. The VM has 6 cores.

| Stuck reads | Default priority | User-initiated | Utility |
|-------------|------------------|----------------|---------|
| 1           | ran              | ran            | ran     |
| 5           | ran              | ran            | ran     |
| 6           | did not run      | ran            | ran     |

A real dead drive, and Run in the app's window, were not tried. The rest of this file was traced through the code.

## Fix

The planned fix is in [UTERM-091](../proposals/UTERM-091-read-and-write-files-in-helpers.md), accepted on 2026-12-28.
Its table of calls that move puts a driver package, and the check of its interpreter, in the reading helper. It says
this closes this bug. M6 builds it, after the helper of M1. It is not in the queue.

A fix ahead of that would read the package on a thread of its drive's own, with a limit for each drive. UTERM-091 would
then replace it. It does not let uniterm quit on a dead SMB drive. `DriveReads.run(onDriveOf:as:)` already takes a body
that opens its own files, so the viewers' turns can be used. The package folder's drive has to be learned from a lookup
helper first. A read that waits for a place also needs words in the pane.

## Triage of 2026-12-30

The code still does what "Cause" says, by a trace. `verifyDriverPackage` calls `verifyPackage` from `Task.detached`
(`MainWindowController+ExecPackage.swift:384-386`), which reaches `PackageSource.read`
(`DriverPackageVerifier.swift:79`). The interpreter check is another detached task
(`MainWindowController+Exec.swift:440`). The VM run above was not repeated. No test asserts which thread either runs
on. `testThePackageLaunchPathHasOnlyItsLocalCallers` in `ExecLaunchIsolationTests.swift:94` checks only who calls the
launch path.

What is recorded about the fix:

- UTERM-091, "Every file call of uniterm's own moves" (lines 163-197, decided by the user on 2026-12-28), moves a
  driver package and its interpreter check into the reading helper, and says this closes this bug. It settles where the
  reads end up. It says nothing about a fix before M6, and neither M1 nor M6 is in the queue. The same entry keeps
  startup-disk files in uniterm, per "Files on the startup disk are read in uniterm".
- UTERM-089 line 1817 (run best guess, 2026-12-27) keeps package reads out of M9. Line 1226 is an As built note that
  says the same.

No ADR or Decision Log entry settles either open decision:

- Fix now or leave it to UTERM-091. The recommendation is to fix now. It ends the stall before two unscheduled
  milestones, and the cost is code that UTERM-091 M6 later replaces.
- What the pane says while a read waits for its drive's turn. The recommendation is to name the drive, as a waiting
  viewer does.

A fix now covers both the package read and the interpreter check.

## Critique 2026-12-30

A second reading upheld the report, by reading the code. Neither a dead drive nor Run in the app was tried.

No contract covers the stall. ADR-07 P2 applies, and no carve-out is stated. UTERM-089, lines 1226 and 1817, leaves the
read out of M9 and files it as this bug.

The reach is narrow. Run on a dead drive holds one thread. `isBusy` blocks a second Run on the same attachment. Closing
the pane, or declaring again, lets the user repeat it, and the old read stays. A stall of the pool takes about as many
stuck reads as the Mac has cores.

Two design calls for a fix now, which the lists above leave out:

- What Run does when the package folder's lookup gets no answer. A fix needs a helper lookup first, so on a dead drive
  that lookup comes before any turn. The folder resolver asks as `.noPane`, at line 28 of `LookupFolderResolver.swift`.
  That request is refused as "drive not answering" while a delayed ended helper remains, at lines 677-679 and 1566-1572
  of `LookupPool.swift`. So Run can end with Restart, where today the strip stays at "is being verified". The other
  choice keeps waiting, as a pane does. `docs/scripting.md` ends a launch folder with the reason.
- Where the interpreter check goes. It is a `stat` and an `access` on another path, which may sit on another drive. It
  can be a helper lookup or a read turn. Line 174 of UTERM-091 settles its last place only.

The "names the drive" entry in UTERM-089, lines 1823-1824, covers viewers and is a run best guess.

A fix now is a medium change at most.

One trap for the fix, with one answer. Closing the pane cancels the held task, at line 772 of
`MainWindowController+Exec.swift`. `DriveReads` then drops the late result, at lines 515-527 of `DriveReads.swift`.
`ControllerSnapshot` is a struct with no cleanup, so its run folder would stay until the next launch. Today's code
releases it, at lines 413-418 of `MainWindowController+ExecPackage.swift`. The fix needs a test for that.

## Decided 2026-12-31

The user answered on 2026-12-31: it is fixed now, ahead of UTERM-091. The package read and the interpreter check take
turns for each drive, as viewers' reads do. Run ends with the reason when the drive does not answer, and the pane names
the drive while a read waits. UTERM-091 later replaces this code.

No design call is left open here.

## Triage 2026-12-31

The bug still holds, by a trace. `verifyDriverPackage` still calls `verifyPackage` from `Task.detached`
(`MainWindowController+ExecPackage.swift:382-384`), and `start` still calls `interpreterProblem()` from another
(`MainWindowController+Exec.swift:440`). Nothing was built or run. The VM run of 2026-12-29 was not repeated. UTERM-091
is accepted, its milestones are all NOT STARTED, and it is not in the queue.

The mechanisms that "Decided 2026-12-31" does not name each have one answer:

- The drive is learned from a helper lookup of the package folder, and of the interpreter path with links followed.
  `DriveReads.run(onDriveOf:as:waiting:)` needs a `FileIdentity`, and a `stat` in uniterm would block. The window's
  `FolderResolving` gives no device, so this needs a seam of its own, asked as `.noPane`. That asker is what ends Run
  when the drive does not answer.
- A lookup that says the path is not there ends Run with today's refusal text for that path.
- Both turns are `.view` reads. A user pressed Run and waits for it.
- Once a read has a place, it has no time limit, as a viewer's read has none. The pane goes on naming a drive that is
  not the startup disk, as a viewer's "Opening" text does. Closing the pane or declaring again withdraws the Run.
- The strip keeps "is being verified." and adds the viewers' words, "Waiting for" and the drive's name.
- A copy that was verified for a Run that is gone is removed. `DriveReads` drops a late result, and
  `ControllerSnapshot` has no cleanup of its own, so the body returns a holder that removes the copy when it is let go.

The fix touches `MainWindowController+ExecPackage.swift`, `MainWindowController+Exec.swift`,
`MainWindowController.swift`, `WindowSet.swift`, `App/AppDelegate.swift`, the lookup seam in WindowKit, a WindowKit
test with a blocking reader, and `docs/scripting.md`.

## Critique 2026-12-31

A second reading of the code and the specs upheld the report. It built and ran nothing. It found that the triage's
plan does not do what was decided: on a drive that has just stopped answering, Run does not end.

Why. The `.noPane` asker refuses only while a helper that was already ended still lingers, at
`LookupPool/LookupPool.swift`, line 677. A helper that somebody waits on is never ended, and Run's own lookup is such
a wait. So on a hard NFS mount the first Run after the drive dies waits without end. On SMB, UTERM-089, lines 526-527,
records that a frozen share answered a lookup from its cache. If this lookup does the same, the read takes its place
and then stalls, and the plan gives a stalled read no end. The strip has no button while it verifies. The ways out are
closing the pane or declaring again. The line in "Triage 2026-12-31" that the asker is what ends Run is wrong.

The open decision: what ends Run. The precedents pull apart. The user decided on 2026-12-25, in UTERM-089, that no time
limit ends a helper somebody waits on, "so a drive that is only slow is never cut off". The user's answer of
2026-12-31 here says Run ends with the reason. The options, in the critique's order:

1. Limit both waits. The lookup gets a few seconds. The read is limited by lack of progress, not by total time, so a
   slow read that still moves is not cut off. Either limit ends Run with a reason that names the drive, and Restart
   tries again. A drive slow to wake can end a Run that would have worked.
2. Limit the lookup only. A read that stalls after a cached lookup never ends.
3. No limit, name the drive, and add a Cancel to the strip. It never cuts off a slow drive, and it does not do what
   was decided on 2026-12-31, so it is an override of that answer.
4. The triage's plan. Run does not end on a newly dead drive, and the strip offers no way out.

The other mechanisms stand, with these corrections.

- The seam asks for information about the path with links followed, as `HelperFolderLooker.look` does, and does not
  open it. An interpreter that can be run but not read works today.
- Only a lookup that says the path is absent gives today's refusal. One that could not check says so, with its reason.
- The strip names no drive during the lookup or after the place is granted unless the looked-up device is passed to
  `driveName(of:heldOn:)`. `DriveWaiting` fires only while a read waits for a place. The words show after half a
  second, and name no drive for the startup disk, per `docs/interface-guidelines.md`, lines 56-69.
- The late copy. A simpler shape than a holder is open: the turn does only the drive's part, `RealPath.of` and
  `PackageSource.read`, and the local copy, the digests, and the signature check run after it. A cancelled turn then
  has no copy to leak. The user sees no difference between the two.
- The concern about the strip's sentence is stale. `20261206-suspended-driver-strip-cuts-its-sentence.md` is fixed.
- The test needs `verifyPackage` and the controller's `DriveReads` to be injectable. Tests to require: a lookup that
  never answers ends Run with the reason; cancelling during the read leaves no `run.` folder; stuck package reads do
  not stop a detached task of default priority; an interpreter that is executable but unreadable still passes.
- `ExecLaunchIsolationTests.testThePackageLaunchPathHasOnlyItsLocalCallers` matches source text, so the signatures it
  names stay.

Beside this bug: the launch-folder lookup uses the same `.noPane` resolver, at `MainWindowController+Exec.swift`,
lines 283 and 463, so a package whose start folder is on the dead drive can wait there without end too. A limit put
only on the new seam leaves that wait. This fix covers it, or it is filed apart when the fix is built.

## Decided 2026-12-31, on what ends Run

The user answered on 2026-12-31: both waits get a limit. The lookup gets a few seconds. The read ends when it makes no
progress, so a slow read that still moves is not cut off. Either limit ends Run with a reason that names the drive,
and Restart tries again. The stuck read keeps its place until it returns, and its late copy is removed. No design call
is left open. The limits' values are chosen when the fix is built, and recorded with it.

## Fix note

Run and Restart now look up the package folder through a lookup helper, then read it in a `.view` turn of its drive. The
check of an interpreter does the same for the interpreter's path. Only the folder's read is in the turn. The copy, the
digests, and the signature check run after it, on the private folder alone, so a read that is given up makes no copy.

The limits, in `DriverDriveLimits`:

- The lookup gets 5 seconds. A drive that answers does so well within this. One that has to spin up or reconnect first
  is often back by the time the user chooses Restart.
- The read ends after 8 seconds with no answer from the drive. The count starts again with each answer: after the open,
  each listed entry, and each read of up to 64 KiB. It is longer than the lookup's limit, since a lookup can be answered
  from a cache, which leaves the read to be the first call that wakes the drive. It starts once the read has its place,
  so a wait behind other reads is not counted.
- The strip names the drive after half a second.

Nothing is tried again by itself. Run and Restart each start both waits afresh, and the lookup waits out no pause between
helper restarts. The limits run on a clock that stands still while the Mac sleeps.

What a user sees: on a drive that stopped answering, the strip says which drive it waits for, then Run ends with a
reason that names the drive, and offers Restart. The startup disk is not named. A lookup that could not check the path
says so with its reason, where it said "cannot find the package" before.

Files changed, under `Packages/UnitermKit/` unless said: `Sources/WindowKit/DriverDriveChecks.swift` (new),
`Sources/WindowKit/HelperDriverPathLooker.swift` (new), `Sources/WindowKit/MainWindowController+ExecPackage.swift`,
`Sources/WindowKit/MainWindowController+Exec.swift`, `Sources/WindowKit/MainWindowController.swift`,
`Sources/WindowKit/WindowSet.swift`, `Sources/ScriptHost/DriverPackageVerifier.swift`,
`Sources/ControllerPackage/PackageSource.swift`, `Sources/ControllerPackage/PackageFiles.swift`,
`Tests/WindowKitTests/ExecDriverDriveTests.swift` (new), `Tests/WindowKitTests/ExecPaneTests.swift`,
`App/AppDelegate.swift`, and `docs/scripting.md`.

The regression tests are `ExecDriverDriveTests`. They use a blocking read in place of a drive, and a clock the test
moves. No real frozen drive was tried.

Not covered by this fix:

- A Run that waits for a place, behind reads that hold all four of its drive's places, has no limit, as a viewer's read
  has none. The strip names the drive meanwhile.
- The lookup of the launch folder has no limit. See "Critique 2026-12-31".
- One stuck read on SMB still keeps uniterm from quitting, which is its own bug.

Added 2026-12-31: the wait for a place now has its limit, so the first item above no longer holds. Run ends once no read
on the drive has answered for 8 seconds, with the read's reason, and Restart starts the count afresh. It is the read's
own limit, counted from when the wait began and again from each answer. An answer is a read that returned, or one that
asked between its chunks whether it is still wanted. Nothing is counted against the drive while every place is held by a
read that is done with it. Viewers' waits are as they were. Files changed, under `Packages/UnitermKit/`:
`Sources/SourceAccess/DriveReads.swift`, `Sources/WindowKit/DriverDriveChecks.swift`, and
`Tests/WindowKitTests/ExecDriverDriveTests.swift`, with `docs/scripting.md`.

## Decided 2026-12-31, after the fix, on the wait for a place

The user answered on 2026-12-31: the wait for a read place ends when no read on that drive has answered for 8
seconds. Run then ends with the reason that names the drive, and Restart tries again, as for the other two limits. A
Run that waits behind a read that still moves is not cut off. It is built as a change of its own after the fix.
