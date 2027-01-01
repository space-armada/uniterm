# Numbering a download loses its extension when a joining character sits before the dot

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Observed:** 2026-12-31, by a triage of the hidden download name during a bug sweep
**Validation:** confirmed on the naming functions alone, compiled on this Mac. Whether a real download delivers such a
name was not checked, though WebKit passed other characters outside ASCII through
**Purpose:** a second download of one name is numbered before its extension, so the file keeps its type, per the doc
comments on `numbered` in `Packages/UnitermKit/Sources/BrowserModel/DownloadName.swift`.
**Reach:** unproven; a person who downloads a file twice whose name has a character such as U+0D4E right before the
dot of the extension. The page or its server chooses the name.

## Observed

`x<U+0D4E>.pdf` numbers as `x<U+0D4E>.pdf 2`. The number goes after the extension, so the second file has no `.pdf`
ending.

## Cause

`DownloadName.split` finds the extension by character. U+0D4E joins the dot after it into one character, so no
character equals a dot and the name reads as having no extension.

## Repro

Compile `DownloadName.swift` and call `numbered` on `x<U+0D4E>.pdf` with that name taken. Expected: `x<U+0D4E> 2.pdf`.
Actual: `x<U+0D4E>.pdf 2`.

## Fix

The plain fix finds the dot by scalar, as the fix for
`20261230-a-download-named-with-a-dot-and-a-combining-mark-stays-hidden.md` trims by scalar. No design call is known.

Two neighbors of the same kind, neither run: `WindowKit/Screenshots/ScreenshotNaming.swift`, line 56, trims a leading
dot by character; and `isInvisible` in `DownloadName.swift` says it covers "scalars that show nothing", while U+FE0F
and U+034F pass through it anywhere in a name.

## Fix note

`split` in `Packages/UnitermKit/Sources/BrowserModel/DownloadName.swift` finds the dot by scalar, so a numbered or
tagged download keeps its extension. A name too long to keep whole is cut the same way, and one whose stem is a single
oversized character now keeps part of it and its extension.

The two neighbors are fixed too. What shows nothing is decided in one place,
`Packages/UnitermKit/Sources/BrowserModel/ShownName.swift`, which downloads and screenshot names both use. Screenshot
names drop a leading dot by scalar. A joiner, a variation selector, or a flag's tags stay where they change what is
drawn, so emoji and joined scripts keep their look.

Tests: `DownloadNameTests` and `ScreenshotNamingTests`.
