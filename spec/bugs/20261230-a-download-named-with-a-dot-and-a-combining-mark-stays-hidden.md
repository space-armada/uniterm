# A download whose suggested name is a dot and a combining mark keeps its leading dot, and is hidden

**Status:** open
**Observed:** 2026-12-30, by reading the code beside the deck's dot file test, and by a probe of the trimming loop on
the host
**Validation:** the loop was copied into a scratch Swift program and run on the host. The whole of `sanitize`, and a
real download, were not run
**Purpose:** a download never takes a name with a leading dot that hides the file, per the doc comments in
`Packages/UnitermKit/Sources/BrowserModel/DownloadName.swift`: lines 5-6 name "a leading dot that hides the file" among
what a page may send, and the comment on `sanitize` says "Leading dots and spaces, and trailing dots and spaces, are
trimmed"
**Reach:** a person who downloads a file from a page that suggests a name starting with a dot and then a combining
mark, such as `.` and U+0301 before `profile`. The page or its server chooses the suggested name, so this crosses a
trust boundary. What the page gains is a file in the Downloads folder that Finder does not show

## Observed

`sanitize` trims leading dots by character. A dot followed by a combining mark is one character to Swift, and that
character is not ".", so the loop stops and the dot stays. On disk the name starts with the byte for a dot, and macOS
hides it.

The probe ran the loop on `.` and U+0301 before `profile`. The result still started with the bytes 46, 204, 129. A
plain `.profile` came out as `profile`.

A zero-width joiner after the dot does not work this way. `sanitize` drops format characters before it trims. A
combining mark is not a format character, so it is kept.

## Cause

`sanitize`, in `DownloadName.swift`, trims with
`while let first = name.first, first == "." || first == " " { name.removeFirst() }`. `name.first` is a `Character`,
which joins the dot with the mark after it.

## Repro

1. Have a page offer a download whose suggested name is a dot, then U+0301, then `profile`.
2. Download it in a browser pane.
3. List the Downloads folder with `ls -la`.

Expected: a name with no leading dot, shown in Finder.

Actual, by the probe of the loop: the name keeps its leading dot.

## Fix

Trim by what the file system sees: test the first scalar of the name, and not its first character, so a dot is
dropped whatever follows it. A case in the table of `DownloadNameTests` holds it. No design call is known for the trim
itself. What becomes of a mark left at the start of the name, with nothing to sit on, is for the fix to settle.

Two neighbors, traced and not run:

- `split` in the same file finds the extension with `lastIndex(of: ".")`, also by character. A name such as `x`, then
  U+0600, then `.pdf` has no "." character, so a cut or a numbered name can lose or misplace `.pdf`.
- `WindowKit/Screenshots/ScreenshotNaming.swift`, line 56, trims leading dots the same way, on a title. Who supplies
  that title was not checked.

[A mark after the dot lists a dot file as a deck image](20261230-a-mark-after-the-dot-lists-a-dot-file-as-a-deck-image.md)
asks which sites get one byte-wise test of a leading dot, and names this file among them.

## Second reading, 2026-12-30

A second reader compiled the real `DownloadName.swift` and ran `sanitize`. A dot and U+0301 before `x.png` keeps its
dot, and so does a dot and U+FE0F. The caller is line 282 of `BrowserApplet/BrowserDownloads.swift`. Line 938 of
`spec/proposals/UTERM-005-browser-applet.md` also promises that a page's leading dot is cleaned.

Not checked: whether WebKit cleans the suggested name before uniterm sees it. A real download settles that.

`ScreenshotNaming.swift`, line 56, has the same trim, against lines 432 and 652 of UTERM-054. It was not run.
