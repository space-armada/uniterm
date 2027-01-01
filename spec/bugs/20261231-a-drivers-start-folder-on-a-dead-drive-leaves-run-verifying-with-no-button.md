# A driver's start folder on a dead drive leaves Run verifying with no button

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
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

## Fix note

The user decided on 2026-12-31: it is fixed now, with the limit the package's own lookup has.

Each folder lookup that Run or Restart makes for a driver now has `DriverDriveLimits.lookup`, 5 seconds, on the same
clock and timer as the package's lookup. A lookup past it is taken as a folder that could not be checked, with a reason
that names the drive. The strip names the drive after half a second, also while a launch that may ask is still looking.
These lookups also wait out no pause between a drive's helper restarts.

The lookups covered:

- The launch folder of a package, in `verifyDriverPackage`, and of a bare executable, in `runExecDriver`.
- The launch folder again at the start, in `start`.
- The folders a package lists, and the start folder as written, in `askToLaunchPackage`.
- The folders of a remembered driver approval, and the home folder they are judged by, in `DriverTrust.lookUp`.
- The folders of a controller's approval and the launch folder, in `ScriptHost.coversLaunch`, from both `covered` calls.

What a user sees: a launch folder that does not answer ends Run with the reason, and Restart tries again. A listed or
approved folder that does not answer holds nothing: the launch asks, naming a listed one, with no trust choice.

Files changed, under `Packages/UnitermKit/`: `Sources/WindowKit/DriverDriveChecks.swift`,
`Sources/WindowKit/LookupFolderResolver.swift`, `Sources/WindowKit/MainWindowController+Exec.swift`,
`Sources/WindowKit/MainWindowController+ExecPackage.swift`, `Sources/WindowKit/PaneControlTable.swift`,
`Sources/SourceAccess/FolderResolution.swift`, `Sources/ScriptHost/ScriptConsent.swift`, the tests
`ExecDriverDriveTests`, `ExecLaunchWaitTests`, and `ControllerConsentTests`, and the authority stand-ins in nine
`WindowKitTests` files, with `docs/scripting.md`.

The regression tests use a held lookup and a clock the test moves. No real frozen drive was tried.
