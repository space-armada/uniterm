# A download whose suggested name is a dot and a combining mark keeps its leading dot, and is hidden

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Observed:** 2026-12-30, by reading the code beside the deck's dot file test, and by a probe of the trimming loop on
the host
**Purpose:** a download never takes a name with a leading dot that hides the file, per the doc comments in
`Packages/UnitermKit/Sources/BrowserModel/DownloadName.swift`: lines 5-6 name "a leading dot that hides the file" among
what a page may send, and the comment on `sanitize` says "Leading dots and spaces, and trailing dots and spaces, are
trimmed". Line 938 of `spec/proposals/UTERM-005-browser-applet.md` promises that a suggested name's leading dot is
cleaned
**Reach:** proven on 2026-12-31. A person who downloads from a page whose suggested name puts a space, a tab, or a
zero-width space before a dot and a combining mark or U+FE0F, such as ` .<U+0301>profile`. The page or its server
chooses the name, so this crosses a trust boundary. A link's `download` attribute, a `Content-Disposition` header, and
the URL's path all deliver it. What the page gains is a file of its own content in the Downloads folder that Finder
does not show. See "Triage, 2026-12-31"
**Estimate:** small; needs-design. One decision is open, the one this file names: what becomes of a mark left at the
start of the name. See "Critique 2026-12-31"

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

1. Have a page offer a download whose suggested name is a space, a dot, U+0301, then `profile`.
2. Download it in a browser pane.
3. List the Downloads folder with `ls -la`.

Expected: a name with no leading dot, shown in Finder.

Actual: the file is named `.`, U+0301, `profile`, and is hidden.

A name that starts with the dot itself does not reproduce. WebKit removes leading dots before uniterm sees the name.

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

## Triage, 2026-12-31

Still a bug, with a narrower trigger than first filed.

A probe on the host, macOS 27.0, ran a real `WKWebView` and `WKDownload` against a server on the loopback address. It
compiled `sanitize` and `DownloadFiles.finish` from the source, and downloaded into a scratch folder. It did not run the
app. The download policy in the probe was its own, not the one in `BrowserTab`. It used these routes: a `download`
attribute on a `blob:`, `data:`, and HTTP link, `filename*` and `filename` in `Content-Disposition`, and the URL's path
with and without an empty `download` attribute. All seven routes agreed.

| Suggested by the page | Given to uniterm | On disk | Hidden |
|---|---|---|---|
| `.profile` | `profile` | `profile` | no |
| `.<U+0301>profile` | `<U+0301>profile` | `<U+0301>profile` | no |
| `.<U+FE0F>x.png` | `<U+FE0F>x.png` | `<U+FE0F>x.png` | no |
| ` .<U+0301>profile` | unchanged | `.<U+0301>profile` | yes |
| ` .<U+FE0F>x.png` | unchanged | `.<U+FE0F>x.png` | yes |
| `. .<U+0301>profile` | ` .<U+0301>profile` | `.<U+0301>profile` | yes |
| tab, U+00A0, U+200B, or U+3000, then `.<U+0301>profile` | unchanged | `.<U+0301>profile` | yes |

So WebKit does clean the name first, but it stops at the first character that is not a dot. `sanitize` then drops or
trims what stood before the dot, and its character-wise loop keeps the dot.

What the page gains is small. The file is hidden in Finder, though the status message and the download list still name
it. It is quarantined, and the exclusive rename keeps it from replacing a file. A mark or a variation selector must
follow the dot, so it cannot take a name such as `.zshrc` or `.DS_Store`.

The fix is to trim dots and spaces by `name.unicodeScalars`. It removes dots and spaces only, as the doc comment says,
and leaves a mark that then starts the name. WebKit already hands over `.<U+0301>profile` that way, so such a name
looks the same by either path. Dropping marks would be a new rule that also touches names that never had a dot.

The test needs rows in `testSanitizeTable`, such as ` .<U+0301>profile` and U+200B before the dot. The check
`name.hasPrefix(".")` in `testEveryResultIsASafeName` compares by character too, so it cannot see this fault. It needs
to test the first scalar. The files are `DownloadName.swift` and `DownloadNameTests.swift`. A shared byte-wise test
across sites stays with the call in the deck image bug, and this fix does not depend on it.

The `split` neighbor above names U+0600, which `sanitize` drops as a format character, so that example cannot happen. A
probe with U+0D4E before `.pdf` did fail: the numbered copy was `x<U+0D4E>.pdf 2`. It was run on the functions alone,
and the trim fix does not change it.

## Critique 2026-12-31

A second reading upheld the report, and its own probe wrote real files with the current function and with a copy that
trims by scalar. The app was not run. One decision is open, so the fix was not built in the sweep that found it.

The open decision is the one this file names: what becomes of a mark left at the start of the name. No dated answer,
ADR, or Decision Log entry settles it, and "WebKit already delivers it that way" is a pattern, not a decision. The
options, in the critique's order:

1. Keep the mark. It is the plain behavior: `sanitize`'s doc lists what is dropped, and combining marks are not on the
   list. `<U+0301>profile`, `<U+FE0F>x`, and a lone U+0301 were all created and not hidden. Left undone: a name can be
   only a mark, so ` .<U+FE0F>` becomes a file named just U+FE0F, which should draw as blank, and `<U+FE0F>.profile`
   should look like `.profile`, though Finder shows it. Neither was looked at on screen. `sanitize` already returns a
   lone U+FE0F when given one, so the fix does not create this kind of name. Keeping the mark relies on the fix of
   `20261224-a-name-that-starts-with-a-combining-mark-hides-a-slash-from-path-checks`, closed on 2026-12-30.
2. Trim leading marks along with dots and spaces. ` .<U+FE0F>` becomes `download`. It is a new rule that also changes
   names that never had a dot, so it adds scope.
3. Fall back to `download` only when nothing visible is left. It closes the blank name alone, and also adds scope.

The rest of the fix has one answer.

- Trim by scalar at both ends. Line 56 breaks the same doc sentence at the trailing end: `x<U+0D4E>.` keeps its dot,
  because U+0D4E joins the dot after it. Line 100 in `cut` has the same form. Each end gets a table row.
- A scalar trim is complete for hiding. `sanitize` drops controls, format characters, and fillers, and folds every
  space separator to a plain space before the trim. `cut`, `numbered`, and `tagged` never remove the start of a name.
  Look-alikes do not hide a file: U+2024 and U+034F before a dot both gave a file that is not hidden.
- An empty result still becomes `download`, since the guard at line 58 runs after both loops.
- `sanitize` has one production caller, `BrowserDownloads.swift`, line 282. Screenshots and script files use their own
  tests.
- One more visible change: a space followed by a mark, such as ` <U+0301>x`, keeps its leading space today and loses
  it after the fix, as the doc already promises. It gets a table row.
- `testEveryResultIsASafeName` uses `hasPrefix(".")` and `hasSuffix(".")`, which compare by character and cannot see
  this fault. They test the first and last scalar, and the test's inputs gain the new names.

Beside this bug, each in need of a file of its own before this one closes: `split` finds the extension by character,
so `x<U+0D4E>.pdf` numbers as `x<U+0D4E>.pdf 2`; `WindowKit/Screenshots/ScreenshotNaming.swift`, line 56, has the same
leading trim, with its reach not checked; and `isInvisible` says it covers "scalars that show nothing", while U+FE0F
and U+034F pass through it anywhere in a name.

## Decided 2026-12-31, on a mark left at the start

The user answered on 2026-12-31: the mark is kept. Only dots and spaces are trimmed, by scalar and at both ends. No
design call is left open.

## Fix note, 2026-12-31

`sanitize` and `cut` now trim dots and spaces by Unicode scalar, at both ends, in
`Packages/UnitermKit/Sources/BrowserModel/DownloadName.swift`. The rows and checks are in
`Packages/UnitermKit/Tests/BrowserModelTests/DownloadNameTests.swift`.

A download whose suggested name hid a dot behind a space, a tab, or a zero-width space, with a combining mark or
U+FE0F after the dot, now saves without the dot and shows in Finder. The mark is kept. A space before a leading mark,
and a trailing dot that U+0D4E joined to itself, are trimmed too.

The tests failed on the unfixed code and pass after the fix, as part of the `BrowserModelTests` run in the VM. No real
download was run in the app.
