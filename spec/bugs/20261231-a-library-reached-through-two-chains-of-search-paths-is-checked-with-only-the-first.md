# A packaged library reached through two chains of search paths is checked with only the first chain's paths

**Status:** open
**Observed:** 2026-12-31, by a reviewer of the load check's spelling bug during a bug sweep
**Purpose:** every library a native controller loads is a system library or a packaged file, and so is each one that a
packaged library names, per "Verified artifact and run binding" in `spec/proposals/UTERM-004-control-and-trust.md`,
lines 586 to 593, and the doc comment on `MachOLoadCheck`.
**Reach:** the author of a native controller or a native driver package, who writes every packaged byte and load
command. The trust boundary is the user's approval of the package. A library outside the package then runs in an
approved process, though the approved version does not cover its bytes, and whoever can write its path can change it
later with no new review. The author gains no new power over the Mac, since the same proposal accepts that a native
entry can `dlopen` anything. No package like this is known.

## Observed

A package can pass the load check while one of its libraries loads a library from outside the package. Every load
path in it is spelled exactly, so this is not the spelling bug in
`20261230-an-rpath-spelling-the-check-misses-loads-an-unchecked-packaged-library.md`.

## Cause

`MachOLoadCheck` in `Packages/UnitermKit/Sources/ControllerPackage/MachOLoadCheck.swift` keeps its set of checked
libraries keyed by path alone. What a library loads through `@rpath` depends on the search paths it inherits from the
images that loaded it. A library first reached through one chain is never checked again with another chain's search
paths.

## Repro

Built with plain `clang` and no `install_name_tool`, in a scratch folder. Not run through the app.

- `bin/tool` has the search paths `../a` and `../b`. It loads `@rpath/one.dylib`, then `c/C.dylib`.
- dyld takes `a/one.dylib`, which loads nothing else from the package. The check also follows `b/one.dylib`, which has
  the search path `../y` and loads `c/D.dylib`. `D` loads `@rpath/foo.dylib`, and the check finds the clean
  `y/foo.dylib`.
- `c/C.dylib` has the search path `../z` and also loads `D`. The check skips `D` as already checked. dyld resolves
  `foo` to `z/foo.dylib`, which loads a library outside the package.

Expected: the check refuses the package. Actual: the check, given every packaged file, passes it, and running
`bin/tool` loads the outside library.

## Fix

Not chosen. Keying the checked set by the path and the inherited search paths is the plain repair. It can multiply the
work on a crafted package, so it needs a bound, and what the check does at the bound is a design call: refuse the
package, or stop following.

The sentence at the end of "Critique 2026-12-31" in the spelling bug's file, which says the two-chain case showed no
gap, is wrong and is corrected with this file.
