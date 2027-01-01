# The text viewer's find bar does not fit a narrow pane

**Status:** open
**Observed:** 2026-12-31, while measuring the data viewer's find field in a narrow pane
**Validation:** measured in a throwaway program compiled from the current `FindBarView` source. Not seen in the app, in
a UI test, or in a review screenshot
**Purpose:** the find bar takes a query and steps through its matches in the text viewer, per its commands in
`Packages/UnitermKit/Sources/TextViewerApplet/TextViewerCommands.swift`, from line 33. A pane may be 200 points wide,
per `spec/proposals/UTERM-001-foundation.md`, line 637
**Reach:** anyone who presses Cmd-F in a text viewer in a pane split down to about 300 points or less. What the bar
then looks like in the app is not known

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
