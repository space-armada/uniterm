# The text viewer and the data viewer each build their own find bar

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Observed:** 2026-12-24
**Estimate:** medium; needs-design. One decision is open: the name VoiceOver reads for Done, which the two bars give
differently today. The fix also sets the narrow shape of both bars, so it lands with, or after, the two narrow-pane
bugs. See "Decided 2026-12-31", "Triage after the decisions", and "Critique 2026-12-31"
**Purpose:** a built-in applet uses the standard find bar and adds to it, rather than building its own
(`spec/adr/ADR-17-interface-consistency.md` lines 35-37, accepted; `docs/interface-guidelines.md` line 73)
**Reach:** anyone who presses Cmd-F in a text viewer and in a data viewer; both declare Find…
(`TextViewerApplet/TextViewerCommands.swift` from line 33, `DataViewerApplet/DataViewerCommands.swift` line 25)

## Observed

Found by a survey of the built-in applets against ADR-17, principle P2. The ADR is
`spec/adr/ADR-17-interface-consistency.md`, and its status is accepted.

Both viewers show a find bar with a query field, a match count, previous and next buttons, and a "Done" button. Both
declare "Find…" on Cmd-F, "Find Next" on Cmd-G, and "Find Previous" on Shift-Cmd-G. Each bar is built by its own
code, so the two already differ:

- The data viewer's bar is a tinted strip with a border and a "FIND" caption. The text viewer's bar has neither.
- The placeholder is "Find in document" in the text viewer and "Find in rows" in the data viewer.
- The text viewer has "Use Selection for Find" on Cmd-E. The data viewer has no such command.

A change to one bar does not reach the other.

## Cause

Paths are under `Packages/UnitermKit/Sources/`.

- `TextViewerApplet/FindBarView.swift`: `FindBarView` (line 10) owns its field, with the placeholder on line 42
  and "Done" on line 15.
- `DataViewerApplet/FilterFindChrome.swift`: `FindStrip` (line 222), with "Done" on line 226. It takes its field
  and count from the pane. The file also holds the filter field and the colors of both.
  `DataViewerApplet/DataViewerView.swift`, line 136, sets the placeholder.
- `TextViewerApplet/TextViewerCommands.swift`, lines 33-45: the three find commands and Use Selection for Find.
- `DataViewerApplet/DataViewerCommands.swift`, lines 25-34: the three find commands and Focus Filter.

Each file also declares its own `find` helper for the commands.

## Repro

Open a Markdown file in a text viewer and press Cmd-F. Open a data file in a data viewer and press Cmd-F.

Expected: the same find bar in both.

Actual: two bars that look different, and Cmd-E works in only one.

## Fix

Chosen fix, 2026-12-24: one shared find bar, which both viewers use. A viewer adds to it where its content needs
more.

It needs one design call: whether the data viewer gains Use Selection for Find. The options are to add it, so the
find commands are the same in both viewers, or to leave it to the text viewer alone.

## Chosen fix

Chosen 2026-12-24: one shared find bar, which both viewers use.

- The shared bar is plain.
- The data viewer adds its FIND caption to the shared bar. Its filter field sits beside the find field, and the two need
  telling apart.
- The design call is settled: the data viewer gains Use Selection for Find on Cmd-E.

## Triage on 2026-12-29

### Is it a bug?

Yes, for the two bars. `docs/interface-guidelines.md` line 73, under "Shared Pieces", says "Find uses one find bar".
ADR-17 P2 says an applet adds to the standard piece and "never replaces it with its own version". `FindBarView` and
`FindStrip` are two classes with separate code. Anyone who uses both viewers sees two looks. No data is at risk, and
the two bars answer Return, Shift-Return, Escape, the chevrons, and Done alike.

The case for intended: the data viewer's tint and caption were built on purpose. UTERM-009's M3 As built block records
that on 2026-11-26 the user picked a mockup that sets the find apart from the filter. "The shared find bar" in UTERM-007
means one bar across the text viewer's formats. That explains the tint and the caption, which the shared bar can add.
It does not explain a second class.

The missing Cmd-E is weaker on its own. The guidelines name only Find…, Find Next, and Find Previous.

### Open points

- Use Selection for Find has no defined source in the data viewer. The table selects rows, with no cell or text
  selection. Candidates include a cell of the selected row, the current match, or the text selected in a value popover.
  The "Chosen fix" above adds the command but does not say what it takes.
- The "Chosen fix" makes the shared bar plain, so the data viewer loses the amber strip and border. That changes the
  look recorded as picked on 2026-11-26. Confirm it before building.

Traced in the code, not run in the app. The current tree builds in the VM.

## Triage on 2026-12-30

Still a bug, traced in the code. Not run in the app or the VM. `FindBarView`
(`TextViewerApplet/FindBarView.swift` line 10) and `FindStrip` (`DataViewerApplet/FilterFindChrome.swift` line 356)
are still separate classes. `FindStrip` and the data viewer's placeholder have moved since "Cause" was written, to that
line 356 and to `DataViewerApplet/DataViewerView.swift` line 179.

### Design calls

No Decision Log entry under `spec/proposals/` and no ADR settles any of these. The choices under "Chosen fix" are
recorded, but they cite no answer from the user, and who made them is not confirmed.

1. Whether the data viewer gains Use Selection for Find. Recorded choice: it does, on Cmd-E. This section of the bug
   file names it as a design call. `AppletCatalogTests/BuiltInCommandsTests.swift` lines 100 and 130 assert the
   present find commands of the two viewers.
2. What the command takes in a data viewer. No choice is recorded. The text of a value popover is selectable
   (`DataViewerApplet/ValuePopover.swift` line 48), while the table has no text selection.
3. Whether the shared bar drops the data viewer's amber strip and border. Recorded choice: the shared bar is plain,
   and the data viewer adds its FIND caption. The As built note at
   `spec/proposals/UTERM-009-data-viewer-applet.md` lines 433-434, which credits the user, says the user picked a
   mockup on 2026-11-26 that sets the filter and find apart. A plain bar changes that look.

That one bar serves both viewers needs no further call: ADR-17 P2 and the guidelines say so. The Decision Log entry at
`spec/proposals/UTERM-009-data-viewer-applet.md` line 647, marked as a work-queue best guess, keeps the data viewer's
find query in the pane and apart from the filter. A shared bar does not change that.

Recommendation: share one bar class that a viewer can add a caption and a tint to, so the data viewer keeps the look
recorded as picked. For Use Selection for Find, take the selected text of an open value popover and leave the command
off otherwise. Whether the menu command can reach the pane while the popover has the keyboard is not checked.

## Critique 2026-12-30

A second reading upheld the report for the two bars. It was read in the code and not run.

The missing Cmd-E is no bug taken alone. `spec/proposals/UTERM-009-data-viewer-applet.md`, lines 185-186, lists the
data viewer's find commands without Use Selection for Find, and so does line 73 of the guidelines. The triage above
missed the UTERM-009 lines. Adding Cmd-E is new scope, so the first design call has "do not add it" among its options.

The source the triage recommends for Cmd-E probably fails. `CommandMenu.swift`, line 66, accepts only a key window
whose controller is a `MainWindowController`, for `validateMenuItem` and for `performCommand`. While the value popover's
window is key, an applet's command is off and does nothing. Whether selecting text there makes the popover key is not
checked. A run settles it.

On the tint, two sources pull apart. ADR-17 P1 was widened to cover looks on 2026-12-24, after the mockup pick recorded
for 2026-11-26. That favors a plain bar. P2 lets an applet add what its content needs, which favors the caption and
perhaps the tint.

The added design call is what gives way in a narrow pane. `FindBarView.swift`, line 83, requires a field at least 160
points wide, and its count cannot compress. By arithmetic, a data viewer on that bar trades a find field that vanishes
for one that overflows a pane 200 points wide. The text viewer has that limit today.
[The data viewer's find field vanishes in a narrow pane](20261230-the-data-viewers-find-field-vanishes-in-a-narrow-pane.md)
says to settle the two together.
[The filter's row count hides typed text](20261230-the-filters-row-count-hides-typed-text-in-a-narrow-pane.md) does
not bear on this one. It is in `FilterFieldCell.searchTextRect`, which a shared find bar does not touch.

More places a fix touches:

- A shared home for the bar. `AppletKit` holds `NoticeBar` already.
- `TextViewerView.swift`, line 196, and `TextViewerPane.swift`, line 419, which keeps Done clear of the control badge.
- `DataViewerViewTests.swift`, line 681, `TextViewerRemoteWindowTests.swift`, line 339, and `DataViewerUITests.swift`,
  line 810.
- `DataViewerAppletTests.swift`, lines 858 and 881, only when Cmd-E is added.

The shared class's home, each viewer's placeholder, and keeping both sets of accessibility identifiers each have one
answer.

## Decided 2026-12-31

The user answered two questions on 2026-12-31.

- The data viewer gets no Use Selection for Find on Cmd-E when it moves onto the shared find bar. Only the shared bar
  is built.
- The shared bar keeps the data viewer's amber tint and its FIND caption. It is one bar that a viewer can give a
  caption and a tint, so the data viewer keeps the look the user picked on 2026-11-26.

The narrow shape of the bar follows the user's answer in
[the data viewer's find field vanishes in a narrow pane](20261230-the-data-viewers-find-field-vanishes-in-a-narrow-pane.md):
a second line for the count and the buttons. No design call is left open here.

## Triage after the decisions, 2026-12-31

Still a bug. `FindBarView` (`TextViewerApplet/FindBarView.swift` line 10) and `FindStrip`
(`DataViewerApplet/FilterFindChrome.swift` line 356) are still two classes with separate code. Traced in the code. The
app was not run, and no test fails on this yet. The current tree builds in the VM, and
`testTheFindStripStepsAndCloses` and the text viewer's `FindTests`, 17 tests, pass there.

The four calls listed earlier are answered: no Cmd-E and so no source for it, and the tint and caption stay, under
"Decided 2026-12-31". The narrow shape is the second line, under "Decided 2026-12-31" in
[the narrow data viewer bug](20261230-the-data-viewers-find-field-vanishes-in-a-narrow-pane.md).

The rest each have one answer:

- The shared bar lives in `AppletKit`, beside `NoticeBar`, which both viewers already depend on.
- A viewer passes its placeholder, its accessibility identifiers, and, if it wants them, a caption and a tint. The
  identifiers stay as they are, the nested table's `-nested` suffix included, so the tests keep finding the controls.
- The text viewer keeps `trailingReserve`, which holds Done clear of the control badge.
- Where the two differ in small ways, both take the better one: the button tooltips and Done's VoiceOver label that
  `FindStrip` has.

Order with the narrow pane: `FindBarView` requires a field 160 points wide, and `FindStrip` requires none. So the data
viewer must not move onto the shared bar without the second line. Either the narrow data viewer fix lands first and
its layout moves into the shared bar, or one change does both. The same shape then covers
[the text viewer's bar](20261231-the-text-viewers-find-bar-does-not-fit-a-narrow-pane.md).

The fix touches:

- A new file for the bar in `Sources/AppletKit/`.
- `TextViewerApplet/FindBarView.swift` (removed), `TextViewerView.swift`, `TextViewerPane.swift`, and
  `TextViewerApplet.swift`.
- `DataViewerApplet/FilterFindChrome.swift` and `DataViewerView.swift`.
- Tests: a new one for the shared bar, `DataViewerViewTests.testTheFindStripStepsAndCloses`, the colors tests near
  line 494 of that file, and `TextViewerRemoteWindowTests.testTheFindBarsDoneButtonClearsTheHostsBadge`.

No command changes, so `BuiltInCommandsTests` and `scripts/ui-test-map.txt` need no edit. The map's `AppletKit`,
`TextViewerApplet`, and `DataViewerApplet` entries already name the UI classes, `TextViewerUITests`,
`DataViewerUITests`, `ScreenshotReviewUITests`, and `ShortcutOwnershipUITests` among them.

## Critique 2026-12-31

A second reading of the code and the docs upheld the report. It ran no app and no test. The two bars already share
their keys, their opening and closing, their wrap, and when the chevrons are live, so the merge forces no choice
there. Each viewer builds its own count text.

Open decision. The two bars name Done differently for VoiceOver. One name must win, and the triage gave no reason for
"Close the find bar" over the visible "Done". The longer name may stop Voice Control's "Click Done". That was not
checked.

The narrow shape. This fix cannot be built without the second line, since `FindBarView` requires a 160-point field and
`FindStrip` requires none. The data viewer's shape is decided in
`20261230-the-data-viewers-find-field-vanishes-in-a-narrow-pane.md`. The text viewer's own bug,
`20261231-the-text-viewers-find-bar-does-not-fit-a-narrow-pane.md`, records no answer from the user. ADR-17 P1 and P2
give it the shared bar's shape. One change that closes all three bugs is cleaner than a layout built in `FindStrip`
and then moved.

Details for whoever builds it, each with one answer.

- `trailingReserve` cannot stay as it is. The control badge is 20 points square in the pane's top corner, at
  `WindowKit/PaneFrameView.swift`, line 357 and lines 940-943. In the two-line shape Done moves below it, and the
  field's trailing end takes the corner. The reserve applies to whichever line is on top, and counts toward the width
  that brings the second line. The badge test uses a 700-point pane, so it needs a narrow case.
- The required 160-point field width goes, or yields, in the narrow shape. A 200-point pane with one badge leaves
  about 148 points for the field.
- The bar switches on its own width, not the pane's. The contents sidebar is a fixed 240 points, so a 500-point text
  pane with the sidebar open leaves the bar about 256.
- The switch changes constraints only. `FilterRow`'s doc comment says that moving the field takes the keyboard from it
  during a resize.
- The tint is four colors: the background, the border, the caption, and a count color readable on the strip, at
  `DataViewerView.swift`, line 621. `FilterFindColors` can stay in `DataViewerApplet`.
- Each viewer keeps its own insets and spacing. The badge test pins the text viewer's 10-point margin.
- Identifiers stay as they are, uneven as they are: in a nested table the caption and chevrons carry no `-nested`
  suffix, and the close buttons end in `-close` and `-done`.
- The shared bar exposes its caption and three buttons to `DataViewerAppletTests`, and the text viewer keeps the
  property name `content.findBar`.
- `docs/interface-guidelines.md` names the shared class and its home in the find line, with the narrow shape.

Regression test. "Two classes exist" cannot fail as a behavior test. The narrow layout can: model a test on
`testTheFilterFieldKeepsItsRoomInANarrowPane`, and run it for both viewers. Cover the caption, a long count, the open
sidebar, the badge, and keyboard focus across a resize.

Check when built: a pane 100 points high may have no rows left once the bar has two lines. Nobody has measured it.

Cost of the check. With a new file in `AppletKit`, `make test-changed` selects 29 of 52 UI classes, about 55 minutes,
and 22 package targets, about 36 minutes. The classes that check the changed behavior are `TextViewerUITests`,
`DataViewerUITests`, `ScreenshotReviewUITests`, and `ShortcutOwnershipUITests`, about 8.5 minutes.

## Decided 2026-12-31, on Done's name

The user answered on 2026-12-31: VoiceOver reads "Done" for the find bar's Done button, as its visible label says. No
design call is left open. The narrow shape is settled in the two narrow-pane bugs: the text viewer's bar has it since
"Give the text viewer's find bar a second line in a narrow pane", and the data viewer's strip is decided in
`20261230-the-data-viewers-find-field-vanishes-in-a-narrow-pane.md`.

## Fix note, 2026-12-31

Both viewers use one `FindBar` in `AppletKit`. The data viewer gives it its FIND caption and amber tint, and keeps its
identifiers, insets, and 24-point height. The text viewer gives it the longest count, which keeps its second line.

What a user sees change:

- VoiceOver reads "Done" for the data viewer's Done button.
- The text viewer's arrow buttons have tooltips, and its find field has a VoiceOver label, "Find in document".
- The data viewer's match count has a tooltip. A count with no room is cut at its end, where it pushed the strip past
  the pane's edge before.

The data viewer's strip still keeps one line, and its field still vanishes in a narrow pane. That is
[its own bug](20261230-the-data-viewers-find-field-vanishes-in-a-narrow-pane.md). The shared bar gives a second line to
a viewer that passes `longestCount`, which the data viewer does not yet.

Files, under `Packages/UnitermKit/`: `Sources/AppletKit/FindBar.swift` (new),
`Sources/TextViewerApplet/FindBarView.swift` (removed), `FindCoordinator.swift` and `TextViewerView.swift` beside it,
`Sources/DataViewerApplet/DataViewerView.swift` and `FilterFindChrome.swift`, `DataViewerViewTests.swift` and
`FindBarLayoutTests.swift` in their test directories, and `docs/interface-guidelines.md`.
