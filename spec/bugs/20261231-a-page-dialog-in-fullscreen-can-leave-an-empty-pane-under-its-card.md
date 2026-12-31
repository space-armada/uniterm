# A page dialog in fullscreen can leave an empty pane under its card

**Status:** open
**Validation:** not confirmed as a fault a person can meet; seen once, in a UI test in CI. Eight repeats in the test VMs
passed.
**Observed:** 2026-12-31
**Purpose:** when a page dialog ends a page's fullscreen, the page is in its pane under the dialog's card, per
`spec/proposals/UTERM-078-a-page-may-enter-fullscreen-under-a-bound.md:466`.
**Reach:** anyone who browses a page that fills the screen and then calls `alert()`, `confirm()`, or `prompt()`. It is
rare, and seems to need a slow or busy Mac.

## Observed

The card shows over an empty pane. The page's view is still in WebKit's fullscreen window, which is hidden, and it stays
there. What the page shows after the dialog is answered was not seen, since the test stops first.

`BrowserFullscreenUITests.testAPageDialogInFullscreenLeavesThePageInItsPaneUnderTheCard` failed this way in CI `app (0)`
attempt 1 of #345, run 53000037016. After 10 s the view was still in fullscreen, with the window
`WebCoreFullScreenWindow` and `visible=false`.

## Cause

Not known. In a run that passes, WebKit ends the fullscreen with two calls to
`finishedExitFullScreenAnimationAndExitImmediately`. Right after the second one, the view loses its window and then its
superview. One turn later `viewLeftItsWindow()` in
`Packages/UnitermKit/Sources/BrowserApplet/BrowserTab+Fullscreen.swift` finds it nowhere, and the pane takes it back.

In the failed run both calls ran, and the view was in WebKit's hidden window 10 s later. So one of these happened:

- WebKit never took the view out of its window. uniterm then never looked, since it looks only when the view leaves one.
- WebKit took the view out and put it back before uniterm's one look, and nothing looked again.

The time between the two calls does not tell the runs apart. It was 542 ms in the failed run, and up to about 580 ms in
other tests of the class that passed.

## Repro

None on demand. The test passed 5 times as written, and 3 times with the dialog 5 s after the entry in place of 1.5 s.

## Fix

First learn which of the two it is, from the `fullscreen` lines that "Log where a fullscreen page's view goes" adds to
the kept log. Read them after WebKit's `requestExitFullScreen`. An entry logs a look too, which always finds the page in
WebKit's window that does not show yet.

Then the fix needs a design call. A view taken out of WebKit's window while WebKit still uses it can crash WebKit, as
`BrowserWebView.removeFromPane()` says. The options are:

- Look again until the page is back in its pane or in a window that shows, with a limit.
- Take the page back once WebKit's window is hidden and the tab holds a dialog. This needs a probe that the move is safe
  at that point.
