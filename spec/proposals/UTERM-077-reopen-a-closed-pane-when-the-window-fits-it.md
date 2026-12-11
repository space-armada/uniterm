# UTERM-077: Reopen a Closed Pane When the Window Fits It

**Status:** draft
**Created:** 2026-12-10
**Updated:** 2026-12-10

## Dependencies

- UTERM-013, whose Cmd-Shift-T reopen asks the pane tree to take a closed pane back

## Impacts

None known.

## ADR Deviations

None.

## Summary

Cmd-Shift-T reopens a closed pane whenever the window has room for it. Today a window that is exactly as wide as its
panes' minimums refuses the reopen when the sibling panes have uneven weights. The refusal message says the window is
too small. The window is as large as it was before the pane closed.

## Motivation

`PaneTree.insert(at:in:)` tries two weight sets. The first gives the reopened pane the weight it was closed with. The
second gives it an equal share. Both go through the private `fits`, which lays the candidate out by weight alone, with
no clamping. It refuses any candidate that leaves a pane under its minimum.

In a window with no spare width, every pane must get exactly its minimum. Any uneven pair of siblings puts one of them
under it. The tree's own minimum size says the panes fit, and `insert` never tries the layout that proves it.

A probe at 610 by 400, with a 200 point minimum and a 5 point divider, closed the middle of three panes and asked
`canInsert` for its placement.

| Weights | `canInsert` |
|---|---|
| 1/3, 1/3, 1/3 | true |
| 0.3333, 0.3333, 0.3334 | false |
| 0.4, 0.3, 0.3 | false |

The app's own commands produce uneven weights. `PanePlacementTests` splits, closes, and reopens panes and ends with
0.46875, 0.25, and 0.28125.

`layOut` calls the same `fits` and throws `noRoom` for the same reason. So does the new-window check
`paneAreaHoldsItsPanes`. A fix limited to `insert` leaves those paths refused.

The bug is filed as `spec/bugs/20261205-reopen-refused-in-a-window-that-fits-the-pane.md`. A design critic and two
sweeps disputed whether the weights choice is trivial. This proposal settles it.

## Design Decisions (Settled)

None yet.

## Design Decisions (Open)

### Is the refusal a bug at all?

Candidates, with "no change" first:

- Keep the refusal and reword the message, since the window does fit the pane. The reopen stays unavailable until the
  user widens the window. This is the plain behavior, with no new weights logic.
- Make the reopen work, by one of the options in the next question.

### Which weights does the reopened tree take?

Applies when neither tried weight set fits and the tree's minimum does.

- Keep the recorded weights, and judge `fits` on the clamped layout. The window shows the clamped layout anyway, and no
  weight is lost. `fits` is shared, so `layOut` and the new-window check change too. The test
  `testAWeightThatDoesNotFitFallsBackToAnEqualShare` pins the equal-share fallback and would change. It keeps a 0.05
  weight today in a window where its minimum does not fit, and the new check would keep it in a window where it does.
- Rewrite every split's weights from the clamped frames. Each pane keeps the width it shows now. A later widening no
  longer restores the user's proportions. Rewriting only the split the pane goes into is not enough, since an uneven
  split elsewhere still fails.
- Give every child of the affected split an equal share. This loses the siblings' weights. It moves dividers more than
  the first option does in a window wider than the minimum. An unequal nested layout can still fail.

### Do `layOut` and the new-window check change too?

- Change the shared `fits`, so all three callers agree.
- Add a helper for `insert` alone. `layOut` keeps throwing `noRoom` for the same window, so the layout and the reopen
  disagree.

## Risks

- **A clamped `fits` accepts a weight the old check refused** — likelihood: medium, impact: medium. Mitigation: a test
  above the minimum pins which weights are kept, since a test at exactly 610 points cannot tell the candidates apart.

## Milestones

### M1: Reopen in a window that fits the tree

**Status:** NOT STARTED

Milestones wait for the open questions above.

- Closing the middle of a 0.4, 0.3, 0.3 row and reopening it at 610 by 400 succeeds, and every pane is 200 points wide.
- The 0.3333, 0.3333, 0.3334 row succeeds too.
- A test above the minimum pins which weights the tree keeps.
- `PlaceholderPaneReviewUITests` reopens without widening its window first.

## Decision Log

- 2026-12-10: Drafted from the bug file after a triage run. The user chose to open a proposal over fixing it now.

## References

- `spec/bugs/20261205-reopen-refused-in-a-window-that-fits-the-pane.md`
- UTERM-013: Cmd-Shift-T reopen
