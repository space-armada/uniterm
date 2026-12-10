# A restored terminal reads and deletes its scrollback files on the main thread

**Status:** fixed 2026-12-10
**Fixed:** 2026-12-10
**Estimate:** medium; no open design decisions. An earlier estimate called the read's location non-trivial. The 2026-12-10 triage judged it trivial, and the sweep's critic agreed for a different reason (see "Sweep critique").
**Found:** 2026-12-07, while building the off-main restore step for UTERM-051 M2

## Observed

`TerminalApplet.init(engine:restored:directories:scrollbackStore:)` reads and deletes the saved scrollback of each
tab inside the main-thread build. A shell tab calls `scrollbackStore?.take(id)` at
`Packages/UnitermKit/Sources/TerminalApplet/TerminalApplet.swift` near line 332. A program tab calls
`scrollbackStore?.remove(id)` near line 353.

`ScrollbackStore.take` in `ScrollbackStore.swift` reads the whole file with `Data(contentsOf:)`, decodes it, and then
removes the file. ADR-08 allows only local work whose duration uniterm bounds on the main thread. A scrollback file
has the size of the text the terminal held when the app quit, and the build reads one for every tab of every restored
terminal pane. The wait grows with the tab count and with each tab's scrollback.

## Cause

The restore step that UTERM-051 M2 moved off the main thread decodes the description only. It leaves the file reads in
the build on purpose. `take` deletes the file it reads. A step has no effect a discarded launch would regret, and a
quit during the read discards the step's value. A step that took the text would lose the file for a launch that never
used it.

## Repro

Plant a layout with a terminal pane of many shell tabs, each naming a large scrollback file in the terminal config
folder's `scrollback` folder. Launch. The restored terminal's build reads each file on the main thread. A sample of
the main thread during the launch shows `ScrollbackStore.take` under the build.

Not run. The read is by inspection of the code above.

## Fix

Not settled. Two options.

- The step reads each file and returns the text. A separate main-thread step deletes the file after the build. A quit
  during the read leaves every file in place, since nothing has deleted one. The value then holds the text of every tab.
- The build keeps a path and the pane reads the file when it starts, off the main thread. The pane shows the text a
  moment after the window.

Either option changes when a saved scrollback file is deleted.

## Triage note, 2026-12-10

Still a bug, by inspection. `TerminalApplet.init(engine:restored:...)` still calls `scrollbackStore?.take` per shell tab
(line 445) and `remove` per program tab (line 466). The restore pair at line 478 still decodes only the description.

The earlier estimate called the read's location non-trivial. Judged again, the first option is the complete fix.

- It keeps the text in the tab when the window shows. The second option shows it late and adds an async path in the pane.
- It keeps the step free of effects. The step only reads. `ScrollbackStore` needs a read that does not delete.
- A discarded launch leaves every file in place. The next launch reads them. Today a quit mid-build would lose them.
- Deleting after the build is a cheap `removeItem` per tab. The build keeps `remove` for program tabs.

The fix would touch `ScrollbackStore.swift` (a `peek` read), `TerminalRestoreValue` and `TerminalApplet.swift` (the step
reads, the build assigns the text and deletes). The convenience `restoring:` init keeps `take`. Traced, not run.

## Sweep critique

A critic checked the triage note before the fix was written. It traced the code and ran nothing. It found no
non-trivial decision, and it corrected four points in the note.

- **The stated reason was wrong.** Every restored tab waits for its directory check, and the text is used only when the
  session starts after it. So either option shows the text at the same moment. The first option still wins: it leaves
  every reader of `pendingReplay` unchanged. The second would need a "not read yet" state in `willQuit`, in
  `startSelectedTabInHome`, and in a closed tab's reopen.
- **The delete does not move.** The build deleted the file before, and it deletes it now. Only the read moved earlier.
- **A quit could not land mid-build.** The build runs synchronously on the main thread. Only a crash could lose a file
  there, before and after the fix.
- **The `restoring:` init does not keep `take`.** The restore value's own init reads, and the convenience init calls it.
  The build then has one path, and the existing restore tests cover the path the app registers.

## Fix note, 2026-12-10

The registered restore step now reads each shell tab's scrollback file, and the build assigns the text and deletes the
file. A step whose value is discarded leaves the files on disk for the 30-day sweep. Program tabs still delete their
files unread in the build.

- `Packages/UnitermKit/Sources/TerminalApplet/ScrollbackStore.swift`: new `peek` read that keeps the file. `take` is
  `peek` plus `remove`.
- `Packages/UnitermKit/Sources/TerminalApplet/TerminalDescription.swift`: `TerminalRestoreValue` takes the store and
  holds each shell tab's text.
- `Packages/UnitermKit/Sources/TerminalApplet/TerminalApplet.swift`: the step passes the store, and the build uses the
  value's text and calls `remove`. The `restoring:` init builds its value through the same init.
- Tests: `TerminalScrollbackTests`, `testTheRestoreStepReadsTheScrollbackAndTheBuildDoesNot` and
  `testTheRestoreBuildDeletesTheFileTheStepLeft`.
