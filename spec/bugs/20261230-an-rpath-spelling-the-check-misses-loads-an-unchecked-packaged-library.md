# A respelled `@rpath` load lets a packaged library's own loads go unchecked

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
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
**Estimate:** small; `MachOLoadCheck.swift` and `MachOLoadCheckTests.swift`. No open design decisions, since
"Decided 2026-12-31" settles both calls under "Fix". See "Estimate after the decision".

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

## Critique 2026-12-31

A second reading upheld the report. It read the code and ran three of the built cases again: the two packaged search
paths, `LIB` in the search path, and the long s. Each printed that the check passed, and then ran the outside library.

That a native entry can `dlopen` anything does not make this intended. `spec/proposals/UTERM-004-control-and-trust.md`,
lines 590-593, exempts loading at run time only. The next sentence allows "no silent downgrade" for load commands, and
lines 1495-1500 narrow the check to them. Lines 634-636 say the check is for "ordinary substitution", and lines 98-100
leave an attacker running as the same user out of scope. So the check is worth holding for an honest author: it catches
a dependency outside the package that was left in by mistake, and that could change later with no review. The M5 of
UTERM-004 already fixed a sibling of this fault as a defect, at lines 1055-1057.

The reach is thin and real. The first two cases came from plain `clang`, with no editing of a binary. No real package
is known to do it. Both callers reach `finish`, at line 751 of `ScriptListener.swift` and line 93 of
`DriverPackageVerifier.swift`. The app's path was traced and not run.

What the options above leave out:

- A rival to matching by device and inode: refuse, from the text alone, any packaged candidate that is not the exact
  spelling of a listed path and could name one. It covers an empty name, a `.`, a letter outside ASCII, and a
  difference of ASCII case. Listed paths are plain ASCII with "no second spelling", per lines 558-560 of UTERM-004. It
  needs no lookup on disk and answers alike on every volume. It refuses a package with a case difference that works
  today. The choice between the two is the user's.
- A consequence of matching by device and inode: it newly accepts loads that are refused today, such as
  `@rpath/./lib.dylib`, or a direct load that differs in case.
- Matching by device and inode has to handle `..` as well. A candidate from `@rpath` is joined without `normalized`,
  at line 86 of `MachOLoadCheck.swift`, so a lookup could leave the snapshot. Refusing whatever is no listed file
  covers it, and it needs a test.

`UTERM-066`, lines 827-829, is a run best guess about skip names and settles none of this.

The size is medium. `ScriptListener` and `DriverPackageVerifier` need no edit. Two more cases were tried and showed no
further gap: one library reached through two chains of search paths, and dyld's fallback to `/usr/local/lib`.

## Decided 2026-12-31

The user answered on 2026-12-31: the check matches by exact spelling only. A load path that is not the exact spelling
of a listed file, and could name one, is refused with an error the author can fix. That covers an empty name, a `.`, a
letter outside ASCII, and a difference of case. It needs no lookup on disk. A package with a case difference that works
today is refused.

No design call is left open here.

## Estimate after the decision

Triaged on 2026-12-31 against the decision above. The trust boundary in "Reach" is the user's approval of a package.
What crosses it is the package's load commands, written by its author.

`MachOLoadCheck.swift` with `PathNames.swift` was compiled again on the host, from the current source, with a small
caller. Everything it loaded sat in a scratch folder or in the system. The check passed `sub//lib.dylib`,
`//sub/lib.dylib`, `Sub/lib.dylib`, the long s, `LIB` in the search path, and the two packaged search paths, and each
binary then ran the outside library. It refused the exact spelling, for `outside/evil.dylib`. It also refused `./` and
`sub/../` after `@rpath`, which dyld loads, because no candidate that holds a `.` or `..` can match today.

The fix is in `MachOLoadCheck` alone. `SnapshotWriter.finish` already passes every listed path.

- The rule applies to a packaged candidate, which is the form the chosen option under "Critique 2026-12-31" names. A
  direct `@loader_path` load and a search path are folded by `normalized` before a candidate exists, and the folded file
  is checked. So `@loader_path/.` and a trailing slash in a search path stay accepted.
- A packaged candidate with a letter outside ASCII is refused, since the text cannot say what it names.
- Any other candidate that is no listed path, and equals one after dropping empty names, folding `.` and `..`, and
  lowering ASCII case, is refused. One that names no listed file stays allowed, which a system library beside a packaged
  search path needs. Listed paths are ASCII and unique by case, per `checkPath` and `readFiles` in
  `ControllerDescriptor.swift`.

The tests are the two under "Fix", with a row for each spelling in the decision, in `MachOLoadCheckTests.swift`.

## Correction 2026-12-31

"Critique 2026-12-31" above says that one library reached through two chains of search paths showed no further gap.
That is wrong. A scratch build on 2026-12-31, with every load path spelled exactly, passed the check while dyld loaded
a library from outside the package. It is a separate fault in the same function, filed as
`20261231-a-library-reached-through-two-chains-of-search-paths-is-checked-with-only-the-first.md`. The fix for the
spelling does not close it.

## Fix note 2026-12-31

`MachOLoadCheck` now matches a load to the packaged files by exact spelling, from the text alone. It judges each path
inside the package that a load resolves to, one for each search path of an `@rpath` load:

- One with a character outside ASCII is refused, whether it names a listed file or not.
- One that is no listed path, and equals one after dropping empty names, folding `.` and `..`, and lowering ASCII case,
  is refused. The message names the listed file.
- One that names no listed file is left out, as before.

A search path by itself is not refused for its spelling. A direct `@loader_path` or `@executable_path` load and a search
path are folded before a candidate exists, so `@loader_path/./x` and a search path with a trailing slash stay accepted.
An unused search path with a character outside ASCII stays accepted too. It is refused once an `@rpath` load resolves
through it, a load of a system library included.

A package's author sees these loads refused that passed before: a respelled or non-ASCII packaged candidate beside a
system path or beside another candidate that is listed. That includes a case difference that works today.

This does not make every packaged library checked. A library reached through two chains of search paths is still checked
with only the first chain's, which is filed as
`20261231-a-library-reached-through-two-chains-of-search-paths-is-checked-with-only-the-first.md`.

Files, under `Packages/UnitermKit/`: `Sources/ControllerPackage/MachOLoadCheck.swift` and
`Tests/ControllerPackageTests/MachOLoadCheckTests.swift`. `spec/proposals/UTERM-092-split-paths-by-bytes.md` carries the
change to what it shipped.

The tests build images from load commands alone, so they pin the rule over the text and not what dyld does. The runs on
the host above are the evidence for dyld, and they were not repeated on the fixed check. Every new refusal row in
`testAPackagedFileSpelledAnotherWayIsRefused` and `testAPackagedCandidateOutsideASCIIIsRefused` failed before the fix.
`testADotOrDotDotAfterRpathStaysRefused` passed before and after, so it pins and does not show the bug.

