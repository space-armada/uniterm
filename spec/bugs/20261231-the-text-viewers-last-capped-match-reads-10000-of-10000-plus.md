# The text viewer's find count writes the index of a capped match without its separator

**Status:** open
**Observed:** 2026-12-31, while fixing the find bar's narrow shape during a bug sweep
**Validation:** read in the code. Not run in the app
**Purpose:** the find bar's status says which match is current and how many there are, per UTERM-007's find bar text,
`spec/proposals/UTERM-007-text-viewer-applet.md`, lines 234-242.
**Reach:** a person who searches a document with 10,000 matches or more and steps to a match numbered 1,000 or above.

## Observed

The status reads "10000 of 10,000+". The total has its thousands separator and the index does not.

## Cause

`FindState.status` in `Packages/UnitermKit/Sources/TextViewerModel/FindModel.swift` formats the total and writes the
current index plain.

## Repro

Not run. Search a document for a string that matches 10,000 times or more, and step to the last match. Expected:
"10,000 of 10,000+". Actual, by the code: "10000 of 10,000+".

## Fix

Format the index as the total is formatted. No design call is known. The find bar measures the width of the real
status text, so its narrow shape follows the corrected text with no change.
