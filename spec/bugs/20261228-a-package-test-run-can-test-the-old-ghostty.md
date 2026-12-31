# A package test run can test the old Ghostty after a patch changes

**Status:** open
**Purpose:** A test run links the Ghostty library that the tree names. UTERM-001's criterion reads "A rebuilt GhosttyKit
artifact is picked up without a manual cache clear" (`spec/proposals/UTERM-001-foundation.md:484`), and
`link_artifact` points the package at the artifact keyed by the patches (`scripts/build-ghostty.sh:141-167,202-206`).
**Reach:** Anyone who runs a `make test-package*` target in a warm build folder after the Ghostty artifact changes, such
as after editing a patch or switching branches. The VM keeps one `.build` for every branch
(`scripts/ui-test-vm-guest.sh:19-33`). It was also met in earlier work (`spec/reports/20261207-uterm-050-m1-m3-current-directory-off-main.md:243`).
**Estimate:** small; no open design decisions. Delete the linked package test binary in each SwiftPM build folder before
every package test run.

## Observed

After the set of Ghostty patches changes, `make test-package-select` can run a test binary that still holds the other
library. The run says `GhosttyKit ready` with the right key, builds in 1.6 seconds, and links nothing. A test then
passes or fails for code that is not in the tree.

It misled a check of a real fix. Two tests that hang without a patch passed with the patch removed, three times. Once a
change to a test file forced a link, both hung as they should.

## Expected

A test run tests the Ghostty that the tree names. `scripts/build-ghostty.sh` keys each library by its patches for that
reason.

## Cause

`link_artifact` in `scripts/build-ghostty.sh` points `Packages/UnitermKit/Frameworks/GhosttyKit.xcframework` at the
artifact for the key. SwiftPM did not link again when that link moved to another artifact. Why it missed the change was
not traced.

## Repro

1. Run a package test in `TerminalSurfaceTests` with all patches in `ThirdParty/ghostty-patches`.
2. Move the last patch out of the folder, and run the same test again.
3. Expected: the log has a `Linking UnitermKitPackageTests` line. Actual: `Build complete!`, with no such line.

A CI job that starts from an empty build folder is not affected. The app's Xcode build was not checked.

## Workaround

Change a test file before the run, and look for the `Linking` line.

## Triage, 2026-12-30

Not run again. The filer reproduced it in the UI test VM on 2026-12-28, and UTERM-050's As built notes record the same
behavior (`spec/proposals/UTERM-050-current-directory-never-blocks-the-main-thread.md:510-511`). That note is not a
decision that it is intended. Nothing in the package test recipes or `scripts/build-ghostty.sh` forces a link today. No
Decision Log entry, ADR, or test settles how to force one.

The fix deletes the linked `UnitermKitPackageTests` binary before every package test run, in each build folder the
`Makefile` names. SwiftPM then has to link, and the filer saw a forced link pick up the new library. It does not depend
on why SwiftPM missed the change.

- Recording the artifact key and deleting only when it changes is not enough. A branch without the fix shares the VM's
  build folder, changes the library, and leaves the recorded key alone. The same reason settled the module fix in
  `20261222-a-ui-run-in-the-vm-fails-to-build-after-a-branch-with-another-ghostty-h.md`.
- The cost is one link per test run. It has not been measured.
- The `ghostty` recipe is one place to do it, since every `make` package test target depends on it. A bare `swift test`
  stays affected.
- A fixture in `scripts/test-ci.sh` can check that the binary is gone when a run starts. It cannot reproduce SwiftPM's
  miss, so the repro above needs one run in the VM.

The app's Xcode build is still unchecked for a switch between two artifacts that were already built. UTERM-001's As built
notes saw a relink after a rebuild (`spec/proposals/UTERM-001-foundation.md:502-503`).
