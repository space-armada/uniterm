# A folder deck lists a dot file whose name has a combining mark after the dot

**Status:** open
**Purpose:** a folder deck skips names that start with a dot, such as AppleDouble files, per `docs/scripting.md` lines
947 to 949 and the doc comment on `InputFile.isImageName`.
**Reach:** unproven. It takes a user who runs a declared script on a folder that holds a hidden image named `.`, then a
combining mark or a zero-width joiner, such as `.<U+0301>x.png`, or an image whose name ends in U+0600 or U+06DD before
its extension. Nobody has been shown to have such a file. An AppleDouble file starts with `._`, so it is still skipped.
One untested route could make the first kind, a download from a web page. See "Triage, 2026-12-31".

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

## Critique 2026-12-30

A second reading confirmed the fault and did not find anyone shown to meet it. The estimate is removed until the reach
is shown. The bug stays open.

The purpose holds. `docs/scripting.md`, lines 947-949, the doc comments in `ScriptInputFile.swift`, and line 422 of
UTERM-029 all require that a dot file is skipped. No contract was found for the present behavior.

The paths traced, with a probe that matches the triage's:

- A dot, then a combining mark, a zero-width joiner, or U+FE0F, passes `isImageName`, at line 391. An AppleDouble name
  that starts with `._` is still skipped, even with a mark after it. The deck gets one slide more. Nothing is gained by
  sending such a name on purpose.
- U+0600 or U+06DD before the extension leaves the image out with no word. A PDF named that way falls to the text path,
  at line 233, and is refused as over 8 MiB or as not UTF-8. A rename cures both. Those signs normally stand before
  digits. A name that ends in U+06DD is the likeliest real case, and nobody has shown one.
- An ordinary accent or joiner before the dot, such as `x` and U+0301 before `.png`, works.

One program can make the deck's first kind of name unasked:
[a download named with a dot and a combining mark](20261230-a-download-named-with-a-dot-and-a-combining-mark-stays-hidden.md).
A page can leave such a file in the Downloads folder. A deck run on that folder would then show it. Nobody has run
that.

When the user keeps this open as a bug, which sites change is still an open design call. UTERM-092 covers slashes only,
and ADR-19 leaves out when two names count as the same. The critic recommends `isImageName` and `isPDFName` together,
since both break the same doc and the change is small, with the download name and the Photos library in bugs of their
own. One test for every site is a medium change or more. It spans three modules, `BrowserModel` does not depend on
`PathNames`, per line 236 of `Package.swift`, and the list of sites above leaves out `ScreenshotNaming.swift`.

Not run: the deck's listing and the PDF path. Both were read in the code.

## Triage, 2026-12-31

The behavior still reproduces, but the reach is unproven, so there is no estimate and no fix. The bug stays open.

A probe on the host compiled `isImageName`, `isPDFName`, and the extension table as they are in the source. It created
the files and read their names back with `readdir`. `.<mark>x.png` passed with U+0301, U+200D, and U+FE0F.
`x<U+0600>.png` and `x<U+06DD>.png` were refused. `._<U+0301>x.png` and `.x.png` were refused. `isPDFName` answered false
for `x<U+0600>.pdf` and `x<U+06DD>.pdf`.

The paths to such a name:

- A person or a tool names a file that way. No example is known.
- A folder from someone else, such as an archive, holds one. Its maker gains one slide that Finder does not show, and
  could as easily add a visible one.
- A page suggests such a download name, the download keeps the leading dot, and the user runs a deck on the Downloads
  folder. No real download has been run, and whether WebKit cleans the name first is not checked. The fix for
  [the download bug](20261230-a-download-named-with-a-dot-and-a-combining-mark-stays-hidden.md) would close this route.

This is not UTERM-092's work. That proposal is implemented, and it covers how a path is split at the slash byte, not how
a name's leading dot or ending is tested.

The check that would settle the reach is a real download of such a name, then a deck run on the folder.

Not run: the deck's listing and the PDF input path, which need a VM. Both were read in the code.
