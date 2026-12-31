# A driver's start folder on a dead drive leaves Run verifying with no button

**Status:** open
**Observed:** 2026-12-31, while the limits on a driver package's lookup and read were built
**Validation:** traced in the code, not run. No frozen drive was tried
**Purpose:** Run ends with a reason when a drive stops answering, and Restart tries again, per the user's answer of
2026-12-31 in `20261227-reading-a-driver-package-on-a-dead-drive-holds-a-shared-thread.md`.
**Reach:** a person who presses Run for a driver whose start folder sits on a drive that has just stopped answering,
while the package itself is somewhere that still answers.

## Observed

The lookup of the launch folder in a driver's Run has no time limit. The calls are `resolve` and `trace(directory)`
in `verifyDriverPackage`, in `WindowKit/MainWindowController+ExecPackage.swift`, and `resolve(launch.directory)` in
`runExecDriver` and `start`, in `WindowKit/MainWindowController+Exec.swift`. Each asks with `.noPane`, which refuses
only while an ended helper lingers. So the strip stays on verifying, with no button.

The fix to the package's own lookup and read, "End a driver's Run when its package's drive stops answering", does not
cover this lookup. That bug's "Critique 2026-12-31" says to cover it or file it apart.

## Fix

Not designed. The limit the package's lookup now has, 5 seconds in total, would fit this lookup too.
