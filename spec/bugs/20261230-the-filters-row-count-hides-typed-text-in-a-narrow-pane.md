# The filter's row count hides the typed text in a narrow pane

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Observed:** 2026-12-30
**Estimate:** small; no open design decisions. See "Triage after the decision, 2026-12-31"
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

## Critique 2026-12-31

A second reading upheld the report, by reading the code and by a probe of a plain search field on the host. Neither the
app nor the VM was run, and the drawn overlap was not looked at. It found no doc, ADR, proposal entry, or test that
settles the design call.

The probe gave a field 141 points wide 89 points of text room, and counts of 63, 77, 126, and 170 points. That confirms
the triage's 20, 6, and 0, and the overhangs of 11 and 55 points. The 18 and 4 in the table under "Repro" are slightly
off. The field does not clip by default. The comment on `sharedFieldWidth`, at lines 226-228 of
`FilterFindChrome.swift`, also promises room for a count and a short word.

The recommendation above rests on a claim that does not hold. "The status bar already shows the same count" fails in a
narrow window. `StatusBarView.fit()`, at lines 194-243 of `WindowKit/StatusBarView.swift`, hides an applet's segments
that do not fit. A window with one pane can be 200 points wide, per lines 651-652 of UTERM-001. That leaves 180 points,
of which the message area keeps 56. A count of 126 or 170 points cannot fit. So hiding the count in the field leaves it
showing nowhere, and that option has to say so.

The critic's ranking:

1. A line under the field. It keeps both the text and the count readable, and is the complete option. It costs table
   height, which was not measured. A count over about 180 points still truncates.
2. Hide the count, and keep it for VoiceOver.
3. Beside the name. Too narrow for a long count, and a nested table has no name.
4. Shorten it. Not enough alone.

An addition to the first or the second: move the filter to its own line sooner, when the widest count would not fit. By
arithmetic, that alone cures the case at 400 points.

One part the triage leaves out has one answer: what decides the change. The count's width changes as the user types, so
a test of whether this count fits can flip in the middle of a word. A stable test is the widest count there can be, "N
of N rows". `isFilterOnOwnLine` alone is not enough, since at 400 points the filter shares its line and still leaves 34
points or none.

The count label that is never hidden before the first filter, at lines 141-159 of `FilterFindChrome.swift`, is real and
nothing a user meets. It keeps 10 points, which leaves 79 at the narrowest, and "Filter rows" needs 63. The fix here can
take it along.

## Decided 2026-12-31

The user answered on 2026-12-31: in a narrow pane the filter's count goes on a line under the field, so the typed text
and the count both stay readable. A very long count is cut short.

No design call is left open here.

## Triage after the decision, 2026-12-31

Still a bug. `FilterFieldCell.searchTextRect` still takes the count's width from the text (`FilterFindChrome.swift` line
193), and the count still has only its place inside the field. Traced in the code. The reproduction above stands.
Nothing was built or run this time, since both test VMs were busy.

How the recorded decision is built. Each point has one answer:

- The count goes under the field when the field cannot hold the widest count and a short word. The widest count is "N of
  N rows", or "N of the first N rows" after a stopped load. It does not change while the user types. A fixed pane width
  would not do: a stopped load's count leaves no text room at 400 points, and a short count fits in less.
- While a load runs, the widest count only grows. So the count can move under the field once, and does not move back.
- The line takes room only while there is a count, as the find strip and the notice bar do when they are empty.
- The line ends at the field's trailing edge and may start at the row's leading edge. The row is 180 points wide in a
  200-point pane, and the longest count measured is 170.
- A longer count is cut at its tail. VoiceOver reads the whole count as before, and a tooltip shows it to everyone else.
- The label moves to `FilterRow`, and only constraints change, so the field keeps the keyboard. `countElement` stays
  among the cell's children, with its frame where the label is drawn. Check that VoiceOver reaches a frame outside the
  field.

The critic's addition, moving the filter to its own line sooner, is not part of the decision and is not needed.

### Beside the find field's fix

[The find field's fix](20261230-the-data-viewers-find-field-vanishes-in-a-narrow-pane.md) does not conflict with this
one. Both change constraints only, cut a count last, keep its whole text for VoiceOver with a tooltip, and add the
narrow shape to `docs/interface-guidelines.md`. They choose the shape differently, and should. The filter's widest count
is known from the row count. The find count's text is not, so it takes a fixed bar width. The two share no code, but
both edit `FilterFindChrome.swift`, `DataViewerView.swift`, and `DataViewerViewTests.swift`, so build one after the
other.

Their heights add up. In a pane 200 points wide and 100 high, with a filter on and find open, the count line pushes the
find strip's first line past the bottom edge by about 6 points. The find fix's second line is below the edge already.
This is arithmetic from the constraints, not measured. The table has next to no room there today.

Files: `DataViewerApplet/FilterFindChrome.swift`, `DataViewerApplet/DataViewerView.swift`,
`Tests/DataViewerAppletTests/DataViewerViewTests.swift`, and `docs/interface-guidelines.md`. The regression test sets a
filter in a narrow pane and reads the text room left in the field.

## Fixed 2026-12-31

In a narrow pane the filter's row count is now on a line under the field. The count moves when the field cannot hold the
widest count, "N of N rows" or "N of the first N rows", and a short word of 40 points. The line takes room only while
there is a count, so the table shifts down once when the first character is typed. A count longer than the row is cut at
its end, with the whole text kept for VoiceOver and shown in a tooltip. A click on a count drawn inside the field still
starts editing.

Two effects a user can see:

- The count can drop below the field although the current count would fit, since the rule uses the widest one.
- Widening a pane can push the count down, when the filter stops having a line of its own and the field gets narrower.

Known limit: in a pane 200 points wide and 100 high, with a filter on and find open, the count's line pushes the find
strip past the bottom edge. This is arithmetic from the constraints, not measured.

The tests read frames in a hosted window. How the line looks, and whether VoiceOver draws its cursor on a count outside
the field, were not checked.

Files changed, under `Packages/UnitermKit/`: `Sources/DataViewerApplet/FilterFindChrome.swift`,
`Sources/DataViewerApplet/DataViewerView.swift`, and `Tests/DataViewerAppletTests/DataViewerViewTests.swift`. Also
`docs/interface-guidelines.md`.
