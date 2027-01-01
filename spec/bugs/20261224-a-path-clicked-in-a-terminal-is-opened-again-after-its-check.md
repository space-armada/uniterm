# A path clicked in a terminal is opened again after its check

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Observed:** 2026-12-24
**Purpose:** a Command-click opens exactly the target uniterm showed, and a path that leads elsewhere opens nothing, per
`spec/proposals/UTERM-015-cross-applet-file-opening.md:433` and `:834`.
**Reach:** a user who Command-clicks a folder printed by a local program that is racing to swap a link into its place,
such as one that may write only inside its own folder. Traced, with the swap probed by a stand-in applet. Not observed
in use.

## Observed

A Command-click on a path first checks that the path names the file it shows, with no link to another file. The viewer
then opens the path again. A program that swaps in a link between the two makes another file open under the path the user
clicked. The file is only shown to the user, and nothing runs or changes.

## Cause

`check(_:)` in `Packages/UnitermKit/Sources/TerminalApplet/TerminalLinks.swift:225` opens the file, compares it, and
closes it. `openLink` in `TerminalApplet.swift:2013` beside it then hands the host a URL made from the path. The router
looks at that path again to choose a viewer, and may wait for the user. The viewer opens the path last.

## Repro

Not run. Print a path from a program that replaces the file with a link to another file just after the check. Command-click
the path. Expected: the file that was checked opens, or nothing does. Actual, by the trace: the link's target opens.

## Fix

It needs a design call, since the open passes through the host:

1. Carry the checked file's identity, its device and file number, with the open. The viewer compares it with the file it
   opened, and refuses when they differ.
2. Hand the opened file itself to the viewer. No second open is left, and every applet's open contract changes.
3. Check again just before the viewer opens. The gap gets shorter and stays.
4. Keep the behavior.

## Fixed So Far

Still open. A clicked file is looked at by a lookup helper, which follows no link, and the viewer makes its first read
from the file that the helper opened. That is the second fix above, for that read.
`testAClickedPathIsReadFromTheFileThatWasChecked` in `StuckOpenTests` puts a link at the path after the check, and fails
when the viewer is handed the path alone.

Viewers' reads now take turns for each drive. That changes where a read runs, and not which file an open reads, so
nothing below changed with it.

What is left:

- The viewer then follows the path, as it does for any file. The text and map viewers compare the path with the file they
  read once their watch is on, see another file there, and load it again. After a swap, a link's target can so still end
  up on screen, after the checked file. This is traced through the code, not run.
- The data and image viewers keep showing the checked file, and say that it was replaced. A later reload, restore, or
  step reads by the path.
- A clicked folder is checked the same way, then listed by the File Explorer, or started in by a terminal, by its path. A
  link that takes the folder's place between the two leads to another folder.

## Design Call

The user decided on 2026-12-27 that a tab opened by a click follows its path like any other tab, with no rule of its own
for a click or a link. That is what the text and map viewers do now. UTERM-090 brings the data and image viewers in line.

A clicked folder still needs a call of its own: the File Explorer and the terminal take a path, not an open folder.

## Triage 2026-12-28

"Observed", "Cause", and "Repro" above describe older code. `check(_:)` is gone. A clicked path is now looked at by
`HelperFileLooker.shown`, and the viewer's first read uses the file that look opened.

Run in the VM with temporary probes, since removed:

- A clicked PDF, replaced by a link to another PDF before the viewer was made, ended up showing the link's target. The
  probe sampled after the open returned, so it did not see the checked file first.
- A clicked folder, replaced by a link to another folder, was handed to a stand-in folder applet by its path. That path
  listed the other folder.
- `testAClickedPathIsReadFromTheFileThatWasChecked`, `testTheDataViewerReadsTheCheckedFile`, and
  `testTheTextViewerFollowsAFileThatReplacedTheCheckedOne` passed.

Traced, not run: the real terminal and File Explorer go to the folder by its path and follow a link there.

### Is it a bug?

Files: no. The first read is from the checked file. Following the path afterwards is what UTERM-090 records under
"Every viewer follows its file in the same way", as the user's decision of 2026-12-27. It names a path clicked in a
terminal and a path with a link on the way. `CheckedFileViewerTests.swift:181` asserts it for the text viewer.

Folders: not settled.

- For a bug: the comment at `Applet.swift:212` says the host "opens what that check opened". A folder is opened again by
  its path. The "As built" notes of UTERM-089 M6 record that gap.
- Against: the program that swaps the folder already runs as the user. It gains no access and sees nothing. It could put
  what it likes in the folder it printed instead. The File Explorer follows its path after the first listing anyway.
- The harm left is that a new shell, which is what a clicked folder opens by default, can start in another folder than
  the name the user clicked. It needs a program to swap the folder between the check and the shell's start.

### Open decision

Is the folder case a bug at all?

1. Keep the behavior and close as by design. Reword the comments at `Applet.swift:212` and `HelperFileLooker.swift:15`
   to say that a folder is opened by its path. This withdraws that promise for folders. Recommended: the program gains
   nothing, and a clicked tab follows its path like any other.
2. Hold the first use to the checked folder's identity. The File Explorer's listing already takes an expected folder.
   The terminal hands libghostty a path, so it could only compare the shell's folder after the start. This is the
   complete option.
3. Check again just before the pane is made. The gap gets shorter and stays.

## Triage 2026-12-30

Traced against the current code, with no new run. A folder still goes to its applet by path:
`RoutedOpener+Wait.swift:203` hands a folder on without the checked folder. The commits since 2026-12-28 do not change
that. UTERM-089 records the gap at line 748 and says this bug stays open, so no contract makes it by design. No decision
by the user about folders is recorded.

The ranking differs from the recommendation under "Open decision". Option 2 is the only one that keeps what
`Applet.swift:212` promises, or detects that it was not kept. Option 1 withdraws the promise for folders. So option 2
ranks first, then option 3, then option 1. Option 2's limit is that a terminal's shell has already started when its
folder can be compared.

## Critique 2026-12-30

A second reading found a contract that covers the folder case, so this may be by design. The estimate is removed until
the user says which it is. The bug stays open.

- `spec/proposals/UTERM-015-cross-applet-file-opening.md` lines 903-905 name the residual: the router and the viewer
  open the verified path by name again after the check, and a same-user process that replaces the path in between
  changes what opens. Lines 870-871 say a folder takes the same check.
- The Decision Log of that proposal accepts the residual under ADR-14, at lines 1355-1357. That entry is a work-queue
  best guess, not an answer the user gave.
- `spec/adr/ADR-14-controller-authority.md` line 32 says uniterm gives no isolation from the user's own processes.
- UTERM-089 records the folder gap at line 748 and does not withdraw that acceptance. The user's decision in UTERM-090,
  lines 43-52, covers viewers and files, not folders.

The reach is real and narrow. `HelperFileLooker.shown` checks the folder, `RoutedOpener+Wait.swift` line 203 drops its
identity, and `makeApplet` in `RoutedOpener.swift` line 690 passes a path. It takes a same-user program that races the
click, which is the case the residual accepts. The shell that starts is the user's own.

One thing is wrong either way. The comment in `AppletKit/Applet.swift`, lines 212-214, says the host "opens what that
check opened". That is false for a folder. It was written on 2026-12-26, after the acceptance.

When the user treats the folder case as a bug, these decisions are open:

- Which option under "Open decision" wins.
- What a terminal does when the folder differs, since its shell has already started: end it, or warn.
- Option 2 is a large change. It changes the open contract across WindowKit, the File Explorer, and the terminal. The
  listing's expected folder exists in `LookupPool.start(folder:)`, but `FolderLister.swift` line 366 passes none.

No swap was run for this reading, and no test asserts the folder behavior.

## Triage 2026-12-31

The folder case may be by design. The contract is the "Residual" under M6 "As built" in
`spec/proposals/UTERM-015-cross-applet-file-opening.md:903`: "The router and the viewer open the verified path by name
again after the check. A same-user process that renames or replaces the path in between changes what opens. ADR-14
accepts this as no isolation from the user's own processes." Line 870 of that file says a folder takes the same check,
and `spec/adr/ADR-14-controller-authority.md:32` holds the statement it relies on. Only the user can close the bug on it.

Against it, the comment at `AppletKit/Applet.swift:212` says the host "opens what that check opened", and the settled
text of UTERM-015, at line 834, opens a clicked target "only if it is exactly that file". Closing as by design leaves
that comment to reword.

Repro for the folder case:

1. A program prints the path of a folder, and the user Command-clicks it.
2. Between the check and the pane's creation, the program replaces the folder with a link to another folder.
3. The applet is handed the clicked path, which now leads to the other folder.

This swap was last run on 2026-12-28, with a stand-in folder applet. It was not run again. No commit since then changes
`HelperFileLooker.swift`, `RoutedOpener.swift`, `RoutedOpener+Wait.swift`, or `LookupKit`. `RoutedOpener+Wait.swift:204`
still hands a folder on without the checked folder, and `RoutedOpener.swift:699` passes the path to the applet.

Run in the VM on 2026-12-31: the two `testAClickedPath` tests in `StuckOpenTests` and the eleven tests of
`CheckedFileViewerTests` passed. They cover files. No test covers the folder case.

## Fix Note 2026-12-31

The folder case is not by design. "Path Correctness" in `CLAUDE.md` is the user's standing rule that text on screen
never opens a path other than the one it shows. `spec/proposals/UTERM-015-cross-applet-file-opening.md` and ADR-14 only
accepted the reopen by path as a limit.

A click on a folder now carries the checked folder's device and inode to what receives it.

- The File Explorer lists only that folder until it has listed it once, through the helper's expected folder. Another
  folder at the path shows nothing, and the pane says that it "is not the folder that was clicked, so nothing in it is
  shown." A reload says the same.
- A terminal's child compares the folder it ended in with it, after its `chdir` and before it runs anything. In any
  other folder it starts no shell, also when the launch would have fallen back to home. The tab stays, says "This folder
  was not opened", and offers Try Again and Start in Home Folder. Ghostty patch `017-required-start-directory.patch`
  does this.

One more way for a clicked file to be read by its path is closed too. A click made while a large batch held every place
for a checked file looked at the file again, and read whatever was there by then.

A tab follows its path after its first listing or its shell's start, as the decision of 2026-12-27 says for any tab. A
tab that still waits, or was refused, is saved as its path alone. A restore or a reopen of it goes by the path.

Files changed:

- `ThirdParty/ghostty-patches/017-required-start-directory.patch`
- `App/AppDelegate.swift`
- In `Packages/UnitermKit`: `Package.swift`, and under `Sources`:
  - `AppletKit/DirectoryWaitingView.swift`
  - `FileExplorerApplet/`: `DragCheck.swift`, `ExplorerTab.swift`, `FileExplorerApplet.swift`,
    `FileExplorerApplet+Routing.swift`, `FileExplorerView.swift`, `FolderLister.swift`, `FolderLooking.swift`,
    `FolderProblem.swift`
  - `FileRouting/FileLook.swift`
  - `ReplApplet/ReplApplet.swift`
  - `SourceAccess/CheckedFile.swift`
  - `TerminalApplet/TerminalApplet.swift`
  - `TerminalSurface/`: `GhosttyCallbacks.swift`, `GhosttySurfaceView.swift`, `TerminalSession.swift`
  - `WindowKit/`: `HelperFileLooker.swift`, `RoutedOpener+Wait.swift`

