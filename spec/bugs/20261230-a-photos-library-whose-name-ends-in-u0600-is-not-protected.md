# A Photos library whose name ends in U+0600 is not treated as a protected place

**Status:** open
**Purpose:** a read scope never covers a Photos library by containing it, wherever the library sits, per the doc
comments in `Packages/UnitermKit/Sources/SourceAccess/ProtectedLocations.swift` at lines 3 to 8 and 26.
**Reach:** unproven. It takes a library whose name ends in U+0600 or a like sign, and a program's read scope on a folder
that holds it, such as `~/Pictures`. Only a person who types such a name, or a program that renames the library, makes
one. Nobody is shown to do either. A program gains nothing by the rename that it would not get by removing the
`.photoslibrary` ending, which the check, going by name, also misses. See Triage.

## Observed

The program reads inside the library under the folder's approval, with no question for the library. The approval sheet
does not list the Photos library for a scope directory that is the library or lies in it.

## Cause

`ProtectedLocations.place` at line 116 and `ProtectedLocations.labels(lyingIn:)` at line 171 test
`PathComparison.folded(name).hasSuffix(".photoslibrary")`. U+0600 joins the dot after it into one character, so the
suffix does not match.

## Repro

A Swift probe on the host, on 2026-12-30, with `folded` copied from `PathComparison`:

- `folded("x\u{600}.photoslibrary").hasSuffix(".photoslibrary")`: expected true, actual false. The unfolded name gives
  false too.
- The last 14 bytes of the name are `.photoslibrary`.

The open is traced and not run. `ScopedOpen.allows` refuses a path only when `place` finds a protected place in it, and
for this name `place` finds none.

## Fix

Compare the ending by bytes or by unicode scalars, after the same case folding.

Design call: whether only the library suffix changes, or every test of a file name's ending that compares characters.

## Triage, 2026-12-30

The fault is confirmed and nobody is shown to meet it. No estimate is made. The bug stays open.

A second probe on the host ran a copy of `folded`. The suffix test is false for a name that ends in U+0600, U+0601,
U+0605, U+06DD, U+070F, U+0890, U+08E2, U+0D4E, or U+110BD before `.photoslibrary`. It is true for `Photos Library` and
for a name that ends in U+0301. The open and the sheet are traced and not run. `git log -S` shows no change to the
suffix constant since "Let a controller read paths inside an approved directory scope".

The purpose holds. UTERM-015, lines 204-216, requires that a scope never covers the Photos library unless it names it.
That entry is marked autonomous, at lines 1069-1071. UTERM-032, lines 238 and 611, records the library for every folder,
since one "can sit anywhere below a folder". Line 611 is a run best guess. No contract was found for the present
behavior. `ReadScopeTests.swift`, lines 62-64 and 128, require that a library is left out, which a fix keeps.

One effect beyond "Observed": `labels(leftOutOf:)` does not read the name. So the sheet for a scope over `~/Pictures`
still says the Photos library is left out, which is then false for this library.

Who makes the state:

- The library in the tests has the name `Photos Library.photoslibrary`. The number signs normally stand before digits,
  and U+0D4E before a letter, so a name that ends in one is not ordinary writing. Whether Photos accepts such a name, and
  what a localized macOS names a new library, were not checked.
- A program that renames the library needs write access to the folder that holds it, and runs as the user.

The trust boundary is the read scope of a controller or a driver, per `docs/scripting.md` line 150. UTERM-015, lines
116-122, says it keeps a program with no file access of its own from borrowing the privacy grants of uniterm. Such a
program cannot rename the library. One that can rename it can also drop the `.photoslibrary` ending, and `place` then
finds nothing, with no unusual character. ADR-14, lines 32-33, gives no isolation from a malicious process of the same
user. Whether macOS itself asks before a file inside a library is read, under either name, was not checked.

What a wrong answer costs, when someone does have such a library: a program whose scope holds its parent folder can
name files inside it, with no question for the library.

The check that would show reach: a library with such a name that Photos or a program makes without being asked to.

No decision settles the design call. UTERM-092, line 337, records as undecided an ADR candidate that a check on a path
judges the names the kernel acts on. The sibling
[dot file in a deck](20261230-a-mark-after-the-dot-lists-a-dot-file-as-a-deck-image.md) holds the same call.
