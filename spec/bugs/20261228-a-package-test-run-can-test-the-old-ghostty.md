# A package test run can test the old Ghostty after a patch changes

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Purpose:** A test run links the Ghostty library that the tree names. UTERM-001's criterion reads "A rebuilt GhosttyKit
artifact is picked up without a manual cache clear" (`spec/proposals/UTERM-001-foundation.md:484`), and
`link_artifact` points the package at the artifact keyed by the patches (`scripts/build-ghostty.sh:141-167,202-206`).
**Reach:** Anyone who runs a `make test-package*` target in a warm build folder after the Ghostty artifact changes, such
as after editing a patch or switching branches. The VM keeps one `.build` for every branch
(`scripts/ui-test-vm-guest.sh:19-33`). It was also met in earlier work (`spec/reports/20261207-uterm-050-m1-m3-current-directory-off-main.md:243`).
**Estimate:** medium; no open design decisions. What a run deletes and the UTERM-050 note are settled under
"Decided 2026-12-31". See "Triage, 2026-12-31".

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

## Critique 2026-12-30

A second reading upheld the bug, and found that the fix in the triage above is not complete. It can make a run worse.

The critic built a toy package of two targets with a static xcframework reached through a link, on the host's Swift
6.4.4 with `--build-system native`. It was not run on uniterm or on the pinned Xcode.

- The miss reproduced. After the link moved, SwiftPM copied the library and reported a complete build with no link. The
  old library stayed in the binary.
- With the binary deleted and a struct changed in the header, SwiftPM linked again and did not compile the Swift code
  that imports the header again. The program died with a bus error.
- With that importer's object file deleted, it compiled, linked, and ran correctly.
- With the importer's whole build folder deleted, the build failed for want of `output-file-map.json`.

Eleven of the 15 patches change `ghostty.h`, struct fields and enum cases among them. So deleting the test binary alone
can link the new Ghostty against `TerminalSurface` objects compiled for the old header. Today the old library and the
old objects at least match.

Open design decisions:

- What a run deletes. The critic recommends the objects of every target that imports GhosttyKit, which are
  `TerminalSurface` and `TerminalSurfaceTests`, the latter through `KeyTranslationTests.swift`, line 2. That forces the
  link too. What the extra compile costs on uniterm is not measured.
- The As built note at lines 510-511 of
  `spec/proposals/UTERM-050-current-directory-never-blocks-the-main-thread.md` describes the missing link and says to
  touch a source. A fix contradicts that text, and the workaround it gives has the same header mismatch, since a
  changed test file forces a link only.

Two parts of the triage hold. Deleting at every run, and not by a recorded key, is right for a build folder that
branches share. The `ghostty` recipe reaches every package test and cost target. It also runs for `make build`, which
could delete files under a package run in the same checkout, so a step in the package recipes is safer. That overlap was
not tested.

A regression test can exist, against what the triage says. Copy the Makefile and the scripts as `scripts/test-ci.sh`
does at lines 2642-2747, with a tiny package that has the two target names and two artifacts whose headers differ in a
struct's layout. Stub `build-ghostty.sh` to switch the link, and do not pass `-o ghostty`, which skips a fix in that
recipe. Run the real `test-package-select` recipe twice, and have a test check the library's name and a value of the
struct. Before a fix the second run fails on the old name, and a fix that deletes the binary alone fails on the layout.
It needs macOS with XCTest. Confirm first that it fails on the pinned Xcode: the host's default build system did link
again, and kept a stale header.

That test needs no patch moved in the shared checkout. One run on the real package in the VM is still worth having.

## Decided 2026-12-31

The user answered on 2026-12-31: each package test run deletes the compiled objects of the two targets that import
Ghostty, `TerminalSurface` and `TerminalSurfaceTests`. That forces a compile and a link against the current header and
library. The compile time it adds to a run is measured when it is built.

No design call is left open here. The As built note in UTERM-050 that says to touch a source file is amended with it.

## Triage, 2026-12-31

Traced, not run. No package test recipe in the `Makefile` deletes anything or forces a link, so the bug is still open.
The repro moves a patch and builds another Ghostty, which this run did not do.

What the decision leaves to the build follows from it or from code already here.

- The step sits in every recipe that runs `swift test`, each on its own scratch folder: the four `test-package*`
  targets, `test-helper-sandbox`, `test-webkit-smoke`, `fuzz`, and the cost targets. It does not sit in the `ghostty`
  recipe, which `make build` also runs, so a build could delete files under a package run.
- It deletes the object files and keeps each target's build folder. Without the folder's `output-file-map.json` the
  critic's toy build failed.
- The test-name fixture in `scripts/test-ci.sh`, at `expect_filters`, runs the real `test-package-select` recipe in the
  checkout. It needs a scratch folder of its own, or `make test-ci` would delete the checkout's objects.
- The regression test is the two-artifact toy package under "Critique 2026-12-30", run through the real recipe. It
  needs XCTest, so this Mac runs it only in the VM. It has not been run on the pinned Xcode 26.6.
- If that run shows SwiftPM keeping a module compiled from the old header, `scripts/drop-ghosttykit-modules.sh` already
  deletes such modules for the Xcode build, and fits the scratch folder too.

## Fixed 2026-12-31

Each `make` recipe that runs `swift test` now deletes the object files of `TerminalSurface` and `TerminalSurfaceTests`
once, before its first `swift test`, in its own scratch folder. The run compiles both targets against the header the
link names, and links again. A user sees those two targets compile on every package test run. A bare `swift test` is
unchanged.

The step is `scripts/drop-ghostty-objects.sh`. It passes when the scratch folder is missing or holds no `*.build` folder
outside the dependency checkouts, as in CI. It stops the run with "the build layout changed" when the folder holds a
build and neither `TerminalSurface.build` nor `TerminalSurfaceTests.build`. It also stops when a folder for either
target carries a suffix, such as `TerminalSurface-t.build`, even beside the old names, since a scratch folder can keep
both. The pinned Xcode 26.6 writes `arm64-apple-macosx/debug/<target>.build/*.swift.o`, read from the VM's scratch
folder. A folder of either name with no objects passes, as after a run cut short.

Also changed: `Makefile`, `scripts/ci-select.py`, `scripts/test-ci.sh`, `README.md`, and the As built note in UTERM-050.

Tests, in `scripts/test-ci.sh`. Both failed before the fix.

- A fixture with a stand-in `swift` checks every recipe, the layout error, and the empty scratch folder. It runs on any
  Mac.
- A package of the two target names and two library stand-ins, whose structs differ in layout, runs twice through the
  real `test-package-select` recipe. It needs XCTest, so it ran in the VM, and it prints a skip where XCTest is absent.
  Before the fix the second run linked nothing on Xcode 26.6 and answered with the first library.

Measured in one VM, `make test-package-select PACKAGE_TESTS='TerminalSurfaceInfoTests'` with warm objects. Before the
fix the run took 40 s, with a 1.9 s build. After it, two runs took 49 s and 53 s, with builds of 14.5 s and 15.6 s. The
cost targets were not measured.

Not run: the check on the real package with a second Ghostty artifact. The sweep's limits ruled out building Ghostty or
touching its cache. The real `TerminalSurface` against a changed `ghostty.h` is therefore not shown.

Known limit: two package runs at once in one checkout, directly on a Mac, can overlap. The second deletes objects before
SwiftPM's lock makes it wait, and the first can then fail while linking. It fails loudly and does not test the wrong
library. VM runs hold the VM's lock.

The app's Xcode build for a switch between two already built artifacts is still unchecked.
