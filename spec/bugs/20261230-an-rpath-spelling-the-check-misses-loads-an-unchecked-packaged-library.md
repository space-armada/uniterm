# A respelled `@rpath` load lets a packaged library's own loads go unchecked

**Status:** open
**Purpose:** every library a native controller loads is a system library or a packaged file, and so is each one that a
packaged library names, per "Verified artifact and run binding" in
`spec/proposals/UTERM-004-control-and-trust.md`, lines 586 to 593, and the doc comment on `MachOLoadCheck`.
**Reach:** the author of a native controller or native driver package, who writes every packaged byte and load
command. The check is what holds a package to the code its approval covers: `SnapshotWriter.finish` runs it for both,
through `ScriptListener` and `DriverPackageVerifier`. A library outside the package then runs in an approved process,
with what that approval grants, though the approved version does not cover its bytes. Whoever can write its path can
change it later with no new review. The author gains no new power over the Mac, since the same proposal accepts that a
native entry can `dlopen` anything. An author could also meet this by accident: a case difference in an install name or
a search path leaves a packaged library's outside dependency unrefused. No package like that is known.
**Estimate:** medium; `MachOLoadCheck.swift`, maybe `SnapshotWriter.swift`, and `MachOLoadCheckTests.swift`. Two open
design decisions, under "Fix": the empty name, and how a candidate is matched to a listed file.

## Observed

The load check accepts an entry that has both a system search path and a packaged one, and loads
`@rpath/sub//lib.dylib` while the package lists `lib/sub/lib.dylib`. dyld loads the packaged library. The check never
read it, so what it loads can be anything, such as a library outside the package and the system.

`@rpath/Sub/lib.dylib` does the same on a volume that ignores case, which is the default.

## Cause

In `Packages/UnitermKit/Sources/ControllerPackage/MachOLoadCheck.swift`, lines 79 to 109:

- Each search path is joined to what follows `@rpath/`.
- The system candidate, such as `/usr/lib/swift/sub//lib.dylib`, passes `isSystem`, which allows an empty name. No such
  file exists.
- The packaged candidate is `lib/sub//lib.dylib`. It matches no listed path as a whole string, so it is dropped.
- The load passes, since one candidate is a system path.

A system search path is not needed. Any other candidate that is listed lets the load pass too. With two packaged search
paths, `@loader_path/../a` over `a/sub/lib.dylib` and `@loader_path/../b` over `b/sub/Lib.dylib`, a load of
`@rpath/sub/Lib.dylib` checks only the second, and dyld loads the first.

The spelling that differs can be in the search path as well as in the load name, such as `@loader_path/../LIB`. A fix
that reads only what follows `@rpath/` misses it.

The gap is older than the split of paths by bytes, which left the
matching as it was.

## Repro

Run on macOS 27.0, on 2026-12-30, on an APFS volume that ignores case. The binaries were built with `clang`:

- `outside/evil.dylib`, outside the package, prints a line from a constructor.
- `lib/sub/lib.dylib` in the package loads `outside/evil.dylib`.
- `bin/tool` has the search paths `/usr/lib/swift` and `@loader_path/../lib`, and loads `lib.dylib` through `@rpath`.

`MachOLoadCheck.swift` was compiled with `PathNames.swift` and a small caller, and given the two packaged files:

| The entry loads | Expected | The check | Running `bin/tool` |
|---|---|---|---|
| `@rpath/sub/lib.dylib` | refused | refused, for `outside/evil.dylib` | loaded the outside library |
| `@rpath/sub//lib.dylib` | refused | passed | loaded the outside library |
| `@rpath/Sub/lib.dylib` | refused | passed | loaded the outside library |

The linker removes a double slash from an install name, so `install_name_tool -change` set it on the built entry, which
was then signed again.

Traced, not run: a run through `uniterm controller run`, with the app's snapshot of the package. No test was added to
the package.

Run again on 2026-12-31, on the current source, with the same method:

| Search paths and load | The check | dyld |
|---|---|---|
| the two packaged paths above | passed | loaded the outside library |
| `/usr/lib/swift`, `@loader_path/../LIB`; `@rpath/lib.dylib` | passed | loaded the outside library |
| a system and a packaged path; `sub` with U+017F, a long s, for its `s` | passed | loaded the outside library |
| a system and a packaged path; `@rpath/./lib.dylib` | refused | loaded the outside library |
| a system and a packaged path; `@rpath/lib.dylib/..namedfork/data` | passed | refused to load it |

The third row means that lowercasing ASCII letters, or `String.lowercased()`, does not match names as the volume does.

## Fix

Design call for the empty name, with its options:

- Refuse a load path that holds an empty name. It is the stricter rule, and no linker writes such a path. A binary
  edited to hold one that works today would be refused.
- Drop empty names before matching a candidate against the listed files. The library is then checked like any other.
  The check keeps reading a path as the kernel does.

Neither covers the case of a name. A second design call, for that:

- Match a packaged candidate to the listed files as the volume compares names, and check what it matches.
- Refuse a load whose packaged candidate differs from a listed file only by case.

Either way, the test is an entry with a system search path and a packaged one, over a library that loads from outside.
A second test uses two packaged search paths and no system one.

A third option answers both calls, and is the recommendation of the 2026-12-31 triage. `SnapshotWriter.finish` checks a
snapshot that is on disk. The check can ask that folder whether each packaged candidate exists, and which listed file it
is, by device and inode. It then checks that file, and refuses a candidate that exists and is no listed file. The kernel
reads the empty names and compares the case, so the check copies neither rule. A candidate that does not exist stays
allowed, which a system library beside a packaged search path needs. The cost is a lookup passed into `Packaged`, and
tests that build files on disk.

No decision is recorded on either call. A search of the Decision Logs in `spec/proposals/` and of `spec/adr/` found
none, and no test in `MachOLoadCheckTests.swift` asserts that a respelled path passes. The nearest entry is in
`spec/proposals/UTERM-066-verified-identity-for-exec-drivers.md`, lines 827 to 829, marked run best guess. It compares
a descriptor's skip names by folding case, and says nothing about load paths.
