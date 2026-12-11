# A tab's accessibility element cannot scroll the tab bar, against UTERM-053's settled decision

**Status:** fixed 2026-12-10
**Found:** 2026-12-10, while writing hand-check guides
**Estimate:** small to medium; one non-trivial decision: which mechanism gives the element its scroll, or whether the
settled decision changes

## Observed

UTERM-053's decision "The bar owns one accessibility element per tab" says of the element: "Its scroll-to-visible
scrolls the bar". That is at lines 289-290 of
`spec/proposals/UTERM-053-browser-tab-work-never-grows-with-the-tab-count-on-the-main-thread.md`. The Decision Log records the decision on 2026-11-22, and the user accepted the proposal that day.

The element has no such action. The same proposal's As built says so at lines 450-451: "The accessibility element has
no scroll-to-visible action. Swift 6 offers no override for it on the element. VoiceOver scrolling stays as the bar's
own focus scroll gives it." The Decision Log entry of 2026-12-08 at lines 606-607 is a work-queue best guess.

The decision rejected this outcome by name, at lines 293-295: "Relying on VoiceOver's own scrolling was rejected. Only
a manual VoiceOver session can test it, and its fallback leaves off-screen markers unreachable, including UTERM-019's
run-end warning."

So the settled decision is unmet, the gap sits in As built as a best guess, and the decision's text has no marker.
No entry records the user's answer to that best guess.

## Cause

`AppletTabElement` in `Packages/UnitermKit/Sources/AppletKit/AppletTabElement.swift:89-152` overrides press and
show-menu, and nothing that scrolls. `AppletTabBar.scrollTabIntoView(at:)` in
`Packages/UnitermKit/Sources/AppletKit/AppletTabBar.swift:729-740` was written for the action. Its comment says "as the
scroll-to-visible action asks". It has no caller in `Packages/`, `App/`, or `UITests/`.

The bar scrolls for the selected tab only, in `scrollSelectedIntoView` at line 519. Nothing scrolls it when
accessibility focus lands on another tab's element. A search of `AppletTabElement.swift` and `AppletTabBar.swift` for
"focus" and "scroll" finds no code that As built's "the bar's own focus scroll" could name.

## Repro

Not run. The effect on a VoiceOver user needs a VoiceOver session.

1. Open enough tabs in one pane that some lie past the bar's trailing edge.
2. With VoiceOver on, move the VoiceOver cursor along the tab bar to a tab that is off screen.
3. Expected, by the decision: the bar scrolls and the tab shows. Actual, by the code: uniterm scrolls nothing. Whether
   VoiceOver scrolls the bar by itself, and whether an off-screen tab's markers and close button can be reached, is
   what the session shows.

## Fix

A design call. The claim "Swift 6 offers no override for it on the element" is unchecked here, and the first two
options rest on it being narrower than it reads.

- Give the element the action another way. The older `accessibilityActionNames` and `accessibilityPerformAction(_:)`
  pair can name `AXScrollToVisible`. Whether an `NSAccessibilityElement` subclass may still override them under Swift
  6, and whether VoiceOver sends the action, needs a probe first.
- Scroll the bar when an element takes accessibility focus, by overriding `setAccessibilityFocused(_:)` on the element
  and calling `scrollTabIntoView(at:)`. This meets the decision's intent without the named action. Whether VoiceOver
  sets that focus as its cursor lands is unchecked, so it needs the same session to prove.
- Keep what shipped. The user changes the decision, the proposal records it with a "Changed by the user" marker, and
  `scrollTabIntoView(at:)` is deleted. This accepts the fallback the decision rejected, so the session in Repro should
  come first.

In every case the dead method either gains its caller or goes.

## Triage notes (2026-12-10, traced, not run)

The code matches the report. `AppletTabElement` overrides press and show-menu only. `scrollTabIntoView(at:)` has no
caller. `scrollSelectedIntoView` scrolls for the selected tab only.

UTERM-053 has status `implemented`. The accepted decision text is at lines 285-291. Its Decision Log entry of
2026-11-22 reads "The bar owns one accessibility element per tab, keyed by ID, and never hands off to a view.
(autonomous) Converged in 1 pass". So the decision is an autonomous run's, and the user accepted the proposal as a
whole that day. The 2026-12-08 entry that dropped the action is a work-queue best guess.

Why it needs design. The fix is a small code change, one override plus one caller. The choice among the three options is
not settled by the code. Two options rest on whether VoiceOver sends the action or the focus change, and only a
VoiceOver session shows that. The third changes a decision the user accepted. That changes behavior a user can observe,
so the user picks it.

A package test could pin the fix, not the VoiceOver delivery. It would sit in
`Packages/UnitermKit/Tests/AppletKitTests/AppletTabBarAccessibilityTests.swift`, using its `makeBar(_:)` harness. Build
a bar of many tabs in a narrow frame. Take the element of a tab past the trailing edge. Invoke the chosen entry point,
either `accessibilityPerformAction(.scrollToVisible)` or `setAccessibilityFocused(true)`. Assert that `bar.scrollOffset`
rises and that the tab's `stripFrame` falls inside the viewport. Before the fix the offset stays 0, so the test fails
for the reason the bug gives. `AppletTabBarTests.swift` lines 157-165 already assert `scrollOffset` in the same style.

## Hand check, 2026-12-10

The VoiceOver session in "Repro" is in the hand-check bundle. The check `uterm-053-m1-many-tabs-voiceover` gained a
last expected item: whether the bar scrolls to show `Tab 300` when the VoiceOver cursor lands on it. Its result is the
evidence the design call waits on.

## Decision, 2026-12-10

The user picked on 2026-12-10: build both routes. The element gets the scroll-to-visible action, and the bar also
scrolls when the element takes accessibility focus. If Swift 6 refuses the action override, the focus route ships
alone. The hand check then confirms which route VoiceOver uses.

## Fixed, 2026-12-10

Both routes are built in `AppletTabElement`.

- The element overrides the older `accessibilityActionNames`, `accessibilityActionDescription(_:)`, and
  `accessibilityPerformAction(_:)`. It lists press, show-menu, and `AXScrollToVisible`. Swift 6 does allow the
  override, so the As built claim was wrong.
- `setAccessibilityFocused(true)` scrolls the bar too.
- Both call `scrollTabIntoView(at:)`, which now has its callers.

`AppletTabBarAccessibilityTests/testScrollToVisibleBringsAnOffScreenTabIntoView` and
`testTakingAccessibilityFocusBringsAnOffScreenTabIntoView` failed before the fix. The first failed with an
unrecognized selector, the second with an offset of 0. `MarkerUITests` and `CommandPaletteUITests` pass, 40 of 40, so
XCUI still reads the tabs.

Not proved: that an assistive app sees the action, and that VoiceOver sends it or sets the focus. A UI test that
performed the action through the accessibility client API was written and dropped. The test runner may not use that
API, and neither may this session's tools, so the test only skipped. The hand check
`uterm-053-m1-many-tabs-voiceover` is the proof that is left. If it shows that the bar does not scroll, reopen this
bug.
