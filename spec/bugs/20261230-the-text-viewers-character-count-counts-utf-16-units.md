# The text viewer's character count counts UTF-16 units, so one emoji reads "2 characters"

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Decision:** decided by the session on 2026-12-31 under the user's delegation. "Characters" in the status bar counts what a
reader sees as characters, which is extended grapheme clusters, Swift's `Character`. An emoji, a flag, a family emoji, and
a letter with combining marks each count as one. A line break counts as one character, CRLF included. An image's
placeholder counts as one, as before
**Estimate:** small; no open design decisions
**Observed:** 2026-12-30, by reading the code beside the text viewer's "1 lines" fix
**Validation:** the lengths were read on 2026-12-31 through the system RTF reader, as in Repro. The status bar was not
read in the running app
**Purpose:** unknown for what one "character" is. The segment tells the reader how big the shown document is, but no
source says in which unit. Searched on 2026-12-31:

- `spec/proposals/UTERM-007-text-viewer-applet.md`: line 134 lists status bar segments and says nothing of the count.
  Line 910 gives the size cap in "UTF-16 characters", which is about the cap and not about the segment
- `spec/adr/`, `docs/`, and `README.md`: nothing about the segment
- the tests: `testTheCharacterCountIsSingularOnlyForOne` in `TextViewerAppletTests.swift` uses only "a" and "ab", which
  every unit counts alike. The UI tests check only that the segment ends in " characters"
- the commit that added the viewer, "Add a text viewer for PDF, RTF, and Word documents": its message does not
  mention the count
**Reach:** a person who opens an RTF or Word document that holds an emoji, or a character outside the Basic
Multilingual Plane, and reads the status bar. The count is higher than the number of characters on screen

## Observed

The status bar of a text pane that shows an RTF or Word document reads "N characters". N is the length of the text in
UTF-16 units. A document that holds only one emoji reads "2 characters". A family emoji joined from several reads more.

## Cause

`show(text:contents:anchor:)` in `Packages/UnitermKit/Sources/TextViewerApplet/TextViewerApplet.swift` sets
`textLength = text.length`, the length of an `NSAttributedString`, at line 1213. `bodySegments` prints it with the
noun "characters".

`Packages/UnitermKit/Sources/QuestionForm/FormChecker.swift`, line 279, counts code points for its own "characters",
so the two places that say "characters" to a person count differently.

## Repro

1. Open an RTF document whose text is one emoji.
2. Read the status bar.

Expected: unknown until the purpose is settled. A reader would likely expect "1 character".

Actual, by the code: "2 characters".

On 2026-12-31 a script run with `osascript -l JavaScript` read three RTF texts with `NSAttributedString`. The `length`
was 2 for one emoji, 8 for a family emoji of three people, and 2 for "e" followed by a combining acute accent. So a
decomposed accented letter is also counted twice.

## Fix

The design call is what "characters" counts. The options:

1. What a reader sees as one character, counted as `Character` in Swift. One emoji is 1, and so is a letter with a
   combining mark. Counting walks the text once.
2. Code points, as the form checker counts. One emoji is 1, a joined family emoji is several, and a letter with a
   combining mark is 2.
3. UTF-16 units, as today. It matches the cap in the proposal and the offsets the viewer's commands take. The noun
   then misleads, so the segment would say what it counts.

The count also takes in line breaks and the placeholder character the document reader leaves for each image. The answer
may need to say whether those count.

Whether this is a bug at all rests on that call, so nothing here is sized.

## Fixed

The text pane's status bar now reports option 1. A document that holds one emoji reads "1 character", and a CRLF is one
character. Plain ASCII reads as before.

The count is taken where the document is decoded, off the main thread, so the pane does no extra walk of the text. At the
4,000,000 unit cap on decoded text, a `swiftc -O` script counted plain ASCII in about 0.02 s and mixed emoji, accents,
and CJK text in about 0.12 s.

A character anchor still indexes UTF-16 units, and the cap on a document's length is still in those units.

Changed, under `Packages/UnitermKit/Sources/TextViewerApplet/`: `DocumentReplyDecoder.swift`, `TextViewerApplet.swift`,
`TextViewerApplet+Aside.swift`, and `TextViewerPane.swift`. The tests are in
`Packages/UnitermKit/Tests/TextViewerAppletTests/TextViewerAppletTests.swift`.
