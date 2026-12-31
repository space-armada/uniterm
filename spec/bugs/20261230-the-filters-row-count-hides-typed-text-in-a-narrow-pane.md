# The filter's row count hides the typed text in a narrow pane

**Status:** open
**Observed:** 2026-12-30
**Estimate:** small; one open design decision, where the count goes when it does not fit
**Purpose:** the filter field hides rows that do not match, per
`spec/proposals/UTERM-009-data-viewer-applet.md:296`. The user needs to see what they typed.
**Reach:** anyone who filters a data file in a pane near 200 points wide, the smallest allowed. A count with more digits
reaches it in wider panes: a stopped load's count leaves no text room in a 400-point pane.

## Observed

While a filter is on, the field shows a count such as "5 of 250 rows" inside it. In a narrow pane the count takes nearly
all the room, so little or none of the typed text shows.

## Cause

`FilterFieldCell.searchTextRect` in `Packages/UnitermKit/Sources/DataViewerApplet/FilterFindChrome.swift` takes the
count's width and 6 points from the text, however little is left.

## Repro

In a 200-point pane the field has 87 points for text and count together. These are worked out from measured widths:

| Count | Count's width | Left for the typed text |
|---|---|---|
| 2 of 3 rows | 63 | 18 |
| 5 of 250 rows | 77 | 4 |
| 1,234 of 250,000 rows | 126 | 0 |

Expected: a short word shows whole.

## Fix

One design call: where the count goes when it does not fit. It can hide, and stay available to VoiceOver. It can shorten
to "5 of 250". Or it can move out of the field, such as beside the file's name, which keeps both readable.

## Triage on 2026-12-31

Still a bug. "Move the data viewer's filter to its own line in a narrow pane" did not fix it. It gives the field its
width, 141 points in a 200-point pane, and left the count and `searchTextRect` alone. The user's decision that "the
filter moves to a line of its own", under "Open decision" in
[the filter row overlaps in a narrow pane](20261224-the-data-viewers-filter-row-overlaps-in-a-narrow-pane.md), settles
where the filter goes, not where the count goes. This file was filed for what that fix left.

Reproduced with a throwaway program outside the repo, compiled on the Mac from the current `FilterField`,
`FilterFieldCell`, and `FilterRow` source, with the header's constraints copied by hand. Neither the app nor the VM was
run. The pane's gutter of 2 points leaves the applet 196 points in a 200-point pane. "Oslo" is 28 points wide.

| Count | Count's width | Text room, 200 pane | 250 | 300 | 400 | 500 |
|---|---|---|---|---|---|---|
| 2 of 3 rows | 63 | 20 | 74 | 124 | 97 | 197 |
| 5 of 250 rows | 77 | 6 | 60 | 110 | 83 | 183 |
| 1,234 of 250,000 rows | 126 | 0 | 11 | 61 | 34 | 134 |
| 1,234 of the first 250,000 rows | 170 | 0 | 0 | 17 | 0 | 90 |

The "200 pane" column is the applet at 196 points. The other columns are applet widths. The room drops at 400 because the
filter shares its line with the file's name, `sales.csv`, there.

A count wider than the field also leaves it. In the 200-point pane the count's frame starts 11 points left of the field
for "1,234 of 250,000 rows", and 55 points left for the stopped load's count. By the frames it would draw over the
funnel, the caption, and past the pane's edge. The drawing was not looked at.

### What is recorded

No Decision Log entry under `spec/proposals/`, no ADR, and no line of `docs/interface-guidelines.md` says what the count
does when it does not fit. Two things bear on the choice:

- `spec/proposals/UTERM-009-data-viewer-applet.md` lines 433-435, an As built note, records that the user picked a mockup
  that sets the filter and find apart. "Set the data viewer's filter and find apart" built it with the count inside the
  field. The note does not mention narrow panes.
- Line 269 of the same file says a stopped load's counts read "X of the first N rows". Shortening must keep "the first".

No test asserts the count in a narrow pane. `testTheFilterFieldKeepsItsRoomInANarrowPane`
(`DataViewerAppletTests/DataViewerViewTests.swift` line 578) sets no filter and reads only the field's frame.

### The design call

The status bar already shows the same count while a filter hides rows, from `tableSegments` in `DataViewerApplet.swift`
near line 1058. It does so for the focused pane, and not while the file is still loading.

- Recommended: hide the count in the field when it would leave the typed text too little room, and keep it for
  VoiceOver. No row of the table is lost. Left undone: an unfocused or still-loading narrow pane shows no filtered count.
- The complete option: in a narrow pane, give the count a line under the field. It hides nothing. It takes table rows in
  a short pane, and a pane may be 100 points high. A line of 180 points fits the longest count measured here.
- Shorten to "5 of 250". Not enough alone: at 200 points only a count up to about 55 points wide leaves "Oslo" whole,
  and "1,234 of 250,000" is 98.
- Move it beside the file's name. The name's line has about 115 points beside "Open..." at 200, too few for the longer
  counts, and a nested table has no name.

A fix touches `DataViewerApplet/FilterFindChrome.swift` and a test in `DataViewerViewTests.swift`. A new place for the
count may also touch the doc comment on `filterCount` in `DataViewerView.swift`.
