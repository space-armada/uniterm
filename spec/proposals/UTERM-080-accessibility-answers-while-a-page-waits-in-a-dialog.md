# UTERM-080: Accessibility Answers While a Page Waits in a Dialog

**Status:** draft
**Created:** 2026-12-10
**Updated:** 2026-12-10

## Dependencies

None.

## Impacts

None known.

## ADR Deviations

None.

## Summary

A snapshot of the app returns while a browser page waits in its own dialog. The card answers alone, so a UI test and VoiceOver can read it.

## Motivation

A page called `confirm()` in a browser pane, and uniterm showed its dialog card over the page. A UI test then asked whether the card's note existed. The XCTest runner logged a snapshot fetch from testmanagerd with a 65-second wait, and the test's 1-minute allowance ended it first. The Light and Dark runs stopped at the same query. The bug is not confirmed. Two runs hung at the same point, and the logs fit this cause. No other cause was ruled out, and VoiceOver was not tried.

The likely cause is in `BrowserView.show(page:)`. It stacks the error page, the dialog card, and the pause view above the web view. The web view stays in the accessibility tree. While the page waits in `confirm()`, its content process does not answer, so a snapshot that asks the web view for its tree does not return. Nothing in `Sources/BrowserApplet` hides the web view from accessibility. `BrowserView` is itself an accessibility group.

Two UI tests avoid the query on purpose. See the doc comment on `testADialogInAControllersTabShowsTheControllerNoteLight` in `UITests/BrowserRemoteUITests.swift`. No test queries the card while the page waits.

The bug is filed as `spec/bugs/20261206-accessibility-stalls-while-a-page-waits-in-a-dialog.md`.

## Design Decisions (Settled)

None yet.

## Design Decisions (Open)

### Which API removes the page from the tree?

- Hide the web view with the accessibility API. Marking it as not an element may pass its children up, so WebKit's web area may stay in the tree.
- Override `accessibilityChildren` on the web view, or on `BrowserView`, to return the card alone while it shows.
- Hide the web view itself. This changes what the pane draws, and a sighted user would no longer see the page under the scrim.

A UI test that queries the card while the page waits settles which one works.

### Does the debugger pause view count?

`BrowserTab.holdsDialog` already groups a debugger pause with a dialog, and the pause view covers the page the same way.

- Cover only the dialog card. Plain behavior.
- Cover the pause view too. The error page is not covered, since a page under it is not waiting.

### Is the rule "card showing" or "process blocked"?

- Derive it from what `BrowserView` shows. The page leaves the tree while the card shows, whatever the process does. A pop-up that shares its opener's process and waits on the opener's `alert()` shows no card, so it still stalls.
- Derive it from the process. This covers the pop-up. It needs a signal for a blocked process, which WebKit may not give.

## Risks

- **The cause is wrong** — likelihood: unknown, impact: high. Hiding the page then removes it from VoiceOver while the stall stays. Mitigation: the first milestone confirms the cause with a UI test before any fix.
- **A flag set in `syncDialog` goes stale** — likelihood: medium, impact: medium. `syncDialog` has 11 callers, and the selected web view is swapped in through `show(page:)`. Mitigation: derive the hidden state from what `BrowserView` shows.

## Milestones

### M1: Confirm the cause

**Status:** NOT STARTED

Milestones wait for the open questions above.

- A UI test waits for the card and then queries `browser-dialog-controller` while the page waits in `confirm()`. It hangs today.
- The result says whether the web view's absence from the tree is enough.

## Decision Log

- 2026-12-10: Drafted from the bug file after a triage run. The user chose to open a proposal over fixing it now.

## References

- `spec/bugs/20261206-accessibility-stalls-while-a-page-waits-in-a-dialog.md`
