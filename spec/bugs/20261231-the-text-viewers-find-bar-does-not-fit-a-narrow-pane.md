# The text viewer's find bar does not fit a narrow pane

**Status:** open
**Observed:** 2026-12-31, while measuring the data viewer's find field in a narrow pane
**Estimate:** small; no open design decisions. The narrow shape follows the user's
answer for the data viewer and ADR-17 P1. See "Triage on 2026-12-31"
**Purpose:** the find bar takes a query and steps through its matches in the text viewer, per its commands in
`Packages/UnitermKit/Sources/TextViewerApplet/TextViewerCommands.swift`, from line 33. A pane may be 200 points wide,
per `spec/proposals/UTERM-001-foundation.md`, line 637
**Reach:** anyone who presses Cmd-F in a text viewer whose bar is narrower than about 330 points with a small match
count, or 420 with the longest. That is a narrow split pane, or a pane under about 660 points with the contents sidebar
open. What the bar then looks like in the app is not known

## Observed

The find bar asks for more width than a narrow pane has. In the program, its fitting width was 300.5 points with no
count, and 328 with "1 of 1". Forced to 200 points, its constraints could not all hold, so one was broken.

## Cause

In `Packages/UnitermKit/Sources/TextViewerApplet/FindBarView.swift`:

- Line 83 requires the field to be at least 160 points wide.
- Lines 52-53 give the count a required hugging and a required compression resistance, so it never shrinks.

The bar has one shape, with nothing that gives way.

## Repro

1. Open a text file in a text viewer.
2. Split the pane until it is about 200 points wide.
3. Press Cmd-F, type a query that matches, and look at the bar.

Expected: the field, the count, and the buttons all show.

Actual: not run in the app. By the measurement, the bar needs 328 points.

## Fix

The design call is what gives way in a narrow pane, which is the same call as in
[the data viewer's find field vanishes in a narrow pane](20261230-the-data-viewers-find-field-vanishes-in-a-narrow-pane.md).
[The text and data viewers each build a find bar](20261224-the-text-and-data-viewers-each-build-a-find-bar.md) would
put both viewers on one bar, so one narrow shape then serves both.

A run in the app, or a review screenshot of a narrow text pane with find open, comes first. It shows what a reader sees
today.

## Triage on 2026-12-31

Still a bug. `FindBarView` has one shape, and its constraints are as "Cause" says. Reproduced on this Mac by compiling
the current `FindBarView.swift`, with stand-ins for `FindState` and the theme, into a program that lays the bar out in a
window off screen. The app, the package tests, and the UI tests were not run, since both test VMs were busy.

| Status | Width the bar needs | Bar 300 | Bar 256 | Bar 200 |
|---|---|---|---|---|
| empty | 293 | whole | chevrons squeezed to nothing | chevrons and Done gone |
| 1 of 1 | 328 | chevrons squeezed | chevrons gone, Done cut | chevrons and Done gone |
| 999 of 1000 | 365 | chevrons gone, Done cut | chevrons and Done gone | chevrons, count, and Done gone |
| 999,999 of 1,000,000+ | 422 | chevrons and Done gone, count cut | the same | the same |

At 200 points a count that shows is 4 points wide, whatever it says. The field keeps about 158 of its 160 points. A reader loses
the count and every button. Escape, Return, and Cmd-G were not tried.

The bar's fitting width with no count read 293 here, not the 300.5 under "Observed". The difference is not explained
and changes nothing.

### The narrow shape

The call named under "Fix" is answered. The user answered it on 2026-12-31 for the data viewer, under "Decided
2026-12-31" in [that bug](20261230-the-data-viewers-find-field-vanishes-in-a-narrow-pane.md): the count and the buttons
move to a second line under the field, and a count that is still too long is cut short, with its whole text kept for
VoiceOver. The user also chose one bar for both viewers, under "Decided 2026-12-31" in
[the two find bars](20261224-the-text-and-data-viewers-each-build-a-find-bar.md). ADR-17 P1 asks for the same behavior
in both, so a fix made in `FindBarView` first takes the same shape.

The other points each have one answer:

- A fixed width of the bar itself picks the shape, not the pane's width or the count's. About 422 points holds the field,
  the longest count, and the buttons on one line. The badge's reserve adds to it.
- The badge's reserve applies to whichever line is on top. The field's 160-point minimum yields in the narrow shape.
- The switch changes constraints only, so the field keeps the keyboard during a resize.
- What a short pane gives up, open for the data viewer, does not arise here. The text viewer has no filter row, and its
  document area shrinks under the bar. This is from the constraints and was not measured with two lines.

### Where the fix goes

The shared bar carries this bug: it replaces `FindBarView`, and it cannot be built without the second line, since
`FindStrip` requires no field width. Building the layout there builds it once. This bug can also be fixed first and alone
in `FindBarView`, without the shared bar's open call on Done's VoiceOver name. The layout then moves into the shared bar.

A fix on its own touches `TextViewerApplet/FindBarView.swift`, a new test in `Tests/TextViewerAppletTests/`, and the
find line of `docs/interface-guidelines.md`. The test opens find in a narrow pane and resizes with find open, with a
long count, the sidebar, the badge, and keyboard focus.
