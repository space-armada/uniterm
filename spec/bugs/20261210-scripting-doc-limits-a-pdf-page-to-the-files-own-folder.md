# The scripting doc says a PDF page shows only from the file's own folder, and one above it shows too

**Status:** fixed 2026-12-10
**Fixed:** 2026-12-10. The paragraph in `docs/scripting.md` now says the PDF may lie anywhere on the file's volume, and
that one above the file's folder shows. No test could fail first. The existing
`MarkdownAppletTests/testAUserOpenedFileShowsPDFPagesAndSentMarkdownShowsNone` pins the behavior the doc now states.
The volume rule is still a run's best guess of 2026-12-08. See "Fix".
**Found:** 2026-12-10, while writing hand-check guides
**Estimate:** small; no open design decisions. The fix is one doc paragraph, `docs/scripting.md:910-912`. The contract
names the answer: UTERM-029 (status implemented) says at lines 148-150 that a PDF in a document the user opened
follows the volume rule, "so one above the document's folder on the same volume shows". Its As built (lines 395-396)
and the passing test agree. Rewording the doc restores that contract. No package test can fail before a doc-only fix.
The 2026-12-08 Decision Log entry calls the rule a run's best guess. Reversing it is a separate decision, and would
change code, test, proposal, and doc.

## Observed

`docs/scripting.md:910-911` says: "A Markdown file the user opens shows a PDF page the same way when the PDF lies in
the file's own folder. It follows the same rule as any image beside the document, which keeps to the file's volume."

The first sentence is narrower than the code. A Markdown file the user opens shows a page of a PDF beside it, below
it, and above its folder, as long as the PDF is on the same volume. The second sentence states the real rule, so the
paragraph also disagrees with itself.

UTERM-029's As built has it right: "A page reference in a document the user opened follows `ConfinedFile`'s volume
rule, so a PDF above the document's folder shows, as an image does"
(`spec/proposals/UTERM-029-presentation-extras.md:395-396`).

## Cause

The doc sentence was not updated when the rule was settled. A document the user opened reads its images through
`ConfinedFile.open(name:in:)`. The calls are in
`Packages/UnitermKit/Sources/TextViewerApplet/MarkdownSchemeHandler.swift:391` and `:409`. The folder comes from `MarkdownLoading.swift:30`. The rule keeps a read to the document's volume, not to
its folder.

`MarkdownAppletTests/testAUserOpenedFileShowsPDFPagesAndSentMarkdownShowsNone` pins the behavior. Its file names
`here.pdf`, `sub/below.pdf`, `../above.pdf`, and `missing.pdf`. Line 422 asserts that the first three draw and the last
does not.

## Repro

Read the test above, or by hand:

1. Put `above.pdf` in a folder, and `notes/page.md` under it with the line `![](../above.pdf)`.
2. Open `page.md` in a text viewer.
3. Expected, by the doc's first sentence: alt text. Actual: page 1 of the PDF.

## Fix

Reword `docs/scripting.md:910`. It should say the PDF may lie anywhere the document's images may, which is the
document's volume, and that a PDF above the document's folder shows.

The rule itself is a run's best guess, logged in UTERM-029's Decision Log on 2026-12-08 at lines 578-582: "If this
guess is wrong, the document path confines a PDF to the document's folder while its images do not, which is a special
case." If the user reverses the guess, the doc's first sentence becomes right and the code and the test change. Until
then the code and UTERM-029 agree, and the doc is the odd one out.
