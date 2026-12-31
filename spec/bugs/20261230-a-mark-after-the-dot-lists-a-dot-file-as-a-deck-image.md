# A folder deck lists a dot file whose name has a combining mark after the dot

**Status:** open
**Estimate:** small for the deck's own tests, medium with the sibling sites; one open design call, which sites change.
**Purpose:** a folder deck skips names that start with a dot, such as AppleDouble files, per `docs/scripting.md` lines
947 to 949 and the doc comment on `InputFile.isImageName`.
**Reach:** a user who runs a declared script on a folder that holds a hidden image named `.`, then a combining mark or a
zero-width joiner, such as `.<U+0301>x.png`. Only a person or a program that names a file that way makes one. An
AppleDouble file starts with `._`, so it is still skipped. The same user meets the other half with an image whose name
ends in U+0600 or U+06DD before its extension. Both names are rare. The triage found no program that makes one unasked.

## Observed

The script's `input-images` returns the hidden file's name with the other images.

The same test misses the other way for a name that ends in U+0600 before its extension, such as `x<U+0600>.png`. The
deck leaves that image out.

## Cause

`InputFile.isImageName` in `Packages/UnitermKit/Sources/ScriptRuntime/ScriptInputFile.swift`, at line 391, tests the
name by characters. `name.hasPrefix(".")` is false when a mark joins the dot. `name.lastIndex(of: ".")` is nil when
U+0600 joins it.

## Repro

A Swift probe on the host, on 2026-12-30:

- `".\u{301}x.png".hasPrefix(".")`: expected true, actual false. The same for U+200D and U+FE0F.
- `"x\u{600}.png".lastIndex(of: ".")`: expected an index, actual nil.

The listing itself is traced and not run. `listImages` in the same file asks `isImageName` of each entry, at line 496,
and lists what passes.

## Fix

Test the first byte for the dot, and find the extension's dot by its byte.

Design call: whether only this function changes, or every test of a file name that compares characters. `isPDFName`
beside it is one. `"x\u{600}.pdf".lowercased().hasSuffix(".pdf")` is false, so such a PDF is read as a text input.

## Triage, 2026-12-30

Still a bug. A second probe on the host ran a copy of `isImageName` and got the results above. It also got false for
`x<U+06DD>.png`, and true for no `._` name. The listing and the PDF path are traced and not run. No later commit changes
either test. "Split paths at the slash byte in the checks that guard files" and "Read every remaining path at the slash
byte, and check for new sites" cover slashes only.

`docs/scripting.md` also says that a regular file whose name ends in `.pdf` is a PDF input, so `isPDFName` breaks a
stated rule too.

No decision settles the design call. UTERM-092 covers slashes, and its check script does too (lines 140 to 160). It
records as undecided an ADR candidate, that a check on a path judges the names the kernel acts on (line 337). ADR-19
does not say when two names count as the same. The test `testTheListingKeepsOnlyImageFilesInsideTheFolder` and UTERM-029
line 422 require that a dot file is skipped, which the fix keeps.

Candidates for the call, the recommended one first:

1. One byte-wise test of a leading dot and of an ending, used by each test of a name that uniterm did not make:
   `isImageName`, `isPDFName`, the `.photoslibrary` tests in `ProtectedLocations` (their own bug), and `DownloadName`.
2. `isImageName` and `isPDFName` only, which leaves the other sites.
3. `isImageName` only, which leaves the PDF read as text.

`FolderScan.swift` line 124 already tests a listed name's first byte for the dot.
