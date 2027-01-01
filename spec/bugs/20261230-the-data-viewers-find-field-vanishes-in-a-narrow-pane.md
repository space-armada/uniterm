# The data viewer's find field vanishes in a narrow pane

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Observed:** 2026-12-30
**Estimate:** small; needs-design. One decision is open: what a short pane gives up once the strip has two lines, since
either the filter field or the Done button and the chevrons are lost to a pointer there. The width at which the strip
changes shape also needs its number. It can be fixed in `FindStrip` without waiting for the shared find bar. See
"Triage after the decision, 2026-12-31" and "Critique 2026-12-31"
**Purpose:** find takes a query and steps through its matches, per
`spec/proposals/UTERM-009-data-viewer-applet.md:415`. A field with no width cannot show the query.
**Reach:** anyone who presses Cmd-F in a data viewer in a narrow split pane. A pane may be 200 points wide.

## Observed

The find field shrinks to nothing, and the bar runs past the pane's trailing edge. The filter row above it is stretched
past the edge too.

## Cause

The find field has no width of its own, and everything else in `FindStrip` keeps its full width. `FindStrip` is in
`Packages/UnitermKit/Sources/DataViewerApplet/FilterFindChrome.swift`.

## Repro

Measured in a temporary package test, since removed, with the count "1 of 1 match". The app itself was not run.

| Pane width | Find field | Find bar | Room for the bar |
|---|---|---|---|
| 400 | 163.5 | 384 | 384 |
| 350 | 113.5 | 334 | 334 |
| 260 | 23.5 | 244 | 244 |
| 200 | 0 | 220.5 | 184 |

A longer count, such as "1 of 2 matches in 2 of 3 rows", leaves less. Expected: the field keeps room to type, and the
bar stays inside the pane.

## Fix

One design call: what gives way. The options are a second line for the count and buttons, as the filter row does, or
hiding the caption or the count. A second line hides nothing.

[One shared find bar](20261224-the-text-and-data-viewers-each-build-a-find-bar.md) is already chosen for both viewers,
so settle this with it.

## Triage on 2026-12-31

Still a bug. "Move the data viewer's filter to its own line in a narrow pane" fixed no cause cited here. It changed
`FilterRow`, and `FindStrip` (`FilterFindChrome.swift` line 356) has no narrow shape. This file was filed after that
commit. `testTheFilterFieldKeepsItsRoomInANarrowPane` (`DataViewerAppletTests/DataViewerViewTests.swift` line 583)
never opens find, and no test or review screenshot shows the find bar in a narrow pane.

Reproduced with a throwaway program outside the repo, compiled on the Mac from the current `FilterRow`, `FindStrip`,
and `FindBarView` source, with the data viewer's header constraints copied by hand. Neither the app nor the VM was run.

- With "1 of 1 match", the find field was 163.5, 113.5, 23.5, and 0 points at pane widths 400, 350, 260, and 200. These
  match the table above.
- With "1 of 2 matches in 2 of 3", it was 0 at 260.
- At 200 the program did not run past the edge as the table shows. It squeezed the buttons instead, and with the longer
  count Done had no width. The constraints cannot all hold, so which one gives way can differ.

A pane may be 200 points wide, per `spec/proposals/UTERM-001-foundation.md` line 637.

### The design call

No Decision Log entry under `spec/proposals/`, no ADR, and no line of `docs/interface-guidelines.md` says what the find
bar does in a narrow pane.

Recommended: a second line for the count and buttons, as `FilterRow` does. A second line alone is not enough at 200
points. The count and three buttons with their spacing need 191.5 points with "1 of 1 match", and the pane leaves 184.
So the count also has to truncate, with its whole text still readable by VoiceOver, or take a line of its own. Hiding
the caption frees 35 points and leaves the field about 0 to 30 at 200. Hiding the count loses what find reports.

### Apart from the shared find bar

Yes, it can be fixed apart from
[the two find bars](20261224-the-text-and-data-viewers-each-build-a-find-bar.md). The fix is in `FindStrip`, and needs
none of that bug's open calls. Moving to the shared bar does not fix this one: `FindBarView` asked for 300.5 points with
no count and 328 with "1 of 1" in the same program. So the shared bar needs a narrow shape too, whichever lands first.
Fixed first, this layout has to move into the shared bar with it.

A fix touches `DataViewerApplet/FilterFindChrome.swift`, the count's compression priority in
`DataViewerApplet/DataViewerView.swift` line 190, and a test in `DataViewerViewTests.swift`.

## Critique 2026-12-31

A second reading upheld the report, by reading the code and by measuring rebuilt controls on the host. Neither the app
nor the VM was run. It found no doc, ADR, or test that makes the behavior intended. The nested table's popover is 640
points wide, at line 14 of `NestedTable.swift`, so it is not affected.

The design call stays with the user. Two things were checked against it and settle nothing:

- "UI Feedback" in `CLAUDE.md` takes away the need for a proposal, and makes building now one of the options offered.
  It does not pick the layout.
- For the filter, the choice was the user's: "the filter moves to a line of its own", under "Open decision" in
  [the filter row overlaps in a narrow pane](20261224-the-data-viewers-filter-row-overlaps-in-a-narrow-pane.md). That
  covers the filter only. It supports a second line as the recommendation here, and the question to the user cites it.

Corrections to this file:

- "A second line hides nothing", under "Fix", is false at 200 points.
- The figure of 191.5 points looks wrong. Rebuilt controls measured 184 for the count and the buttons. The conclusion
  stands, since the applet sits inside a gutter of 2 points, at lines 354 and 730-737 of `PaneFrameView.swift`. A pane
  200 points wide gives the bar about 180.
- A line of its own does not save a long count. "1 of 12,345 matches in the first 250,000 rows" is 242 points wide. So
  the count truncates or wraps in every version.

One part the triage above leaves out has one answer: what decides when the bar changes shape. The count changes while
the user types, from "Searching…" to "1 of N matches in…", at lines 436-456 of `DataViewerApplet.swift`. A shape
chosen by whether the count fits could jump in the middle of typing. A fixed width decides it.

One thing to check when it is built, by arithmetic and not run: a pane may be 100 points high. The header with find
open already takes about 96 of them, which is all the applet gets. A second line of about 24 points leaves no rows
there.

The fix can land before the shared find bar. The older line in this file that says to settle the two together differs
from the triage above. ADR-17 P2 means the layout later moves into the shared bar.

## Decided 2026-12-31

The user answered on 2026-12-31: in a narrow pane the count and the buttons move to a second line under the field, as
the filter did. A count that is still too long is cut short, with its whole text kept for VoiceOver.

No design call is left open here. The same shape serves the text viewer once the two share a bar.

## Triage after the decision, 2026-12-31

Still a bug. `FindStrip` (`Packages/UnitermKit/Sources/DataViewerApplet/FilterFindChrome.swift` line 356) still has one
shape, and the count still cannot compress (`DataViewerApplet/DataViewerView.swift` line 190). Traced in the code. The
reproductions above stand. Nothing was built or run this time, since both test VMs were busy.

Fix it now, in `FindStrip`. The shared find bar still has an open call, the name VoiceOver reads for Done, and this bug
needs none of it. The layout later moves into the shared bar.

How the recorded decision is built. Each point has one answer:

- A fixed bar width picks the shape, as under "Critique 2026-12-31". It holds the caption, a field of at least 160 points
  (the figure at `TextViewerApplet/FindBarView.swift` line 83), an ordinary long count, and the buttons. So a count is
  not cut on one line when a second line would show it whole.
- The caption stays beside the field, and only the count and the buttons move, as the decision says.
- The switch changes constraints only, so the field keeps the keyboard during a resize, as `FilterRow` does. That
  replaces the strip's `NSStackView`.
- The count yields before the field and the buttons. VoiceOver reads its whole string as before, and a tooltip shows it
  to everyone else, as the file name's does.
- `docs/interface-guidelines.md` gets the narrow shape in its find line.

A limit to expect. In a pane both about 200 points wide and 100 high, the second line falls below the pane's bottom edge.
The table has no rows there today either. The scroll view's top and bottom constraints must still hold at that size.
Return, Escape, and Cmd-G keep working. This is from the figures above and was not measured.

Files: `DataViewerApplet/FilterFindChrome.swift`, `DataViewerApplet/DataViewerView.swift`,
`Tests/DataViewerAppletTests/DataViewerViewTests.swift`, and `docs/interface-guidelines.md`. The regression test follows
`testTheFilterFieldKeepsItsRoomInANarrowPane`, with find open and a long count.

## Critique 2026-12-31

A second reading upheld the report. It compiled the current `FilterRow` and `FindStrip` with a prototype of the
two-line strip, and ran them on this Mac in a window off screen. The app was not run. With the count "1 of 2 matches
in 2 of 3 rows", 151 points wide, the find field is 0 wide at applet widths 196, 256, and 300, 21 at 346, and 71 at
396. An applet is 4 points narrower than its pane, and the strip 16 narrower than the applet.

One decision is open, so the fix was not built in the sweep that found it: what a short pane gives up. "Triage after
the decision, 2026-12-31" says the second line falls below the pane's bottom edge. With the scroll view's constraints
as they are, it does not. The filter row gives way instead. In an applet 300 wide and 96 high, which is a pane 100
high:

| Shape | Filter field | Done |
|---|---|---|
| Today | 19 high, with Open pushed 7 points above the top | visible |
| Two lines, the scroll view's constraints as they are | 0 high | visible |
| Two lines, the scroll view's bottom at a low priority | whole, 24 high | below the edge, out of a pointer's reach |

A priority of 999 was not enough. Only a low one gave the third row. It applies wherever the filter has a line of its
own, which is below an applet width of 346 to 380 with "sales.csv", and in panes under about 124 points high. At 300
wide Done works today, so either outcome is a loss for a pointer user that the 2026-12-31 answer was not shown. The
table is not empty there today: the probe leaves it 28 points.

The options, in the critique's order.

1. The header keeps its shape, and the scroll view's bottom yields at a low priority. It follows the answer as
   written. The query stays visible, Return, Shift-Return, Cmd-G, and Escape still work, and Edit > Find still steps
   by pointer. Done and the chevrons cannot be clicked in such a pane. It also ends today's squeezed filter field.
2. One line stays when the pane is too short. At 300 wide that leaves about 126 points for the field and the count
   together, so Done stays and the count is mostly cut. It cannot work at 200, and it narrows the answer.
3. The constraints stay as they are, and the filter field disappears with no notice. The critique rejects it.

The width at which the strip takes two lines needs a number. One line needs about 318 points plus the count:

| Count | Count's width | Strip needed | Pane |
|---|---|---|---|
| 1 of 1 match | 63 | 381 | 401 |
| 1 of 2 matches in 2 of 3 rows | 151 | 469 | 489 |
| 1 of 12,345 matches in the first 250,000 rows | 238 | 556 | 576 |
| 999,999 of 1,000,000+ matches in 249,999 of the first 250,000 rows | 362 | 680 | 700 |

The recommendation is a strip of about 556 points, the third row, which is the long count this file already uses. It
stays below 624, the strip's width in the 640-point popover of a nested table, so nested tables keep one line. A
longer count is still cut just above the threshold. A pane of 500 to 575 points then shows two lines even for
"1 of 1 match", at a cost of about 32 points of table height.

For whoever builds it.

- No hysteresis is needed. The strip's trailing edge is pinned to the header, so its width does not depend on its
  shape.
- The wide shape keeps its height of 24 points. Constraints that apply the stack's 4-point insets literally make it
  32.
- The count is cut at the tail, so "1 of 12,345" survives.
- The test opens find in a pane that is already narrow, and also resizes with find open, since a hidden strip has no
  width yet and the shape changes in `updateConstraints`. It asserts that the find field keeps the keyboard across
  the resize, and has a case 96 high for whichever outcome is chosen.
- A strip past the edge may draw over what is below the pane. No `clipsToBounds` was found in the pane or the data
  viewer. Not run.
- The find line of `docs/interface-guidelines.md` is line 74. It is worded as the find bar's rule, not as a claim that
  both viewers do it today.
- The filter count's line, in `20261230-the-filters-row-count-hides-typed-text-in-a-narrow-pane.md`, adds about 18
  points to the header, so panes under about 142 points high would overflow with both. The low priority on the scroll
  view's bottom serves both fixes. They share a file, and land one after the other.

## Decided 2026-12-31, on a short pane and the width

The user answered on 2026-12-31:

- In a pane too short for the two-line strip, the table area gives way. The filter field and the typed query stay
  whole. Done and the chevrons may fall below the pane's edge, where a pointer cannot reach them. Return, Escape,
  Cmd-G, and Edit > Find still work.
- The strip takes two lines when it is narrower than about 556 points.

No design call is left open.

## Fix note, 2026-12-31

In a data viewer whose find strip is narrower than 555 points, which is a pane narrower than about 575, the field is now
on the first line, and the count and the buttons are on the second. The strip is then 60 points high instead of 24. A
count too long for its line is cut at its end, with the whole of it in a tooltip and for VoiceOver. A nested table's
popover keeps one line. In a short pane the table gives way, and what falls below the pane's edge is clipped there.

The fix is in the shared `FindBar`, which "Share one find bar between the text and data viewers" had already given this
shape. The data viewer now names a longest count, which turns it on.

- `Packages/UnitermKit/Sources/DataViewerApplet/DataViewerView.swift`
- `Packages/UnitermKit/Sources/AppletKit/FindBar.swift`, a doc comment only
- `Packages/UnitermKit/Tests/DataViewerAppletTests/DataViewerViewTests.swift`
- `docs/interface-guidelines.md`

Still open, measured in a package test: in a pane 100 points high, where the filter's row count has its own line, the
find field is 12 points past the pane's edge. With the sheet picker showing, it is 18 points past. The table has already
given way there, so the 2026-12-31 answers do not say what else does.

Added 2026-12-31: that case is covered, as decided in the last section. While find is open, the data viewer compares the
pane's height with where the find field's bottom edge falls with the sheet picker and the filter's count line both
shown. That is where the field is laid out, plus the height of each one that is hidden. When the field would fall past
the edge, both are hidden. The status bar still gives the filtered count. The change is in `DataViewerView.swift` and
`FilterFindChrome.swift`, with its tests in `DataViewerViewTests.swift`.

## Decided 2026-12-31, after the fix, on a short pane with a count line or a sheet picker

The user answered on 2026-12-31: while the find field would not fit, the filter's count line and the sheet picker
are hidden, so both fields stay whole. They come back when the pane grows. It is built as a change of its own after
the fix.
