# UTERM-078: A Page May Enter Fullscreen Under a Bound

**Status:** draft
**Created:** 2026-12-10
**Updated:** 2026-12-10

## Dependencies

- UTERM-019, which says trusted input carries user activation and lets a page enter fullscreen
- UTERM-075, whose budget bounds how often a controller takes the user's keyboard or screen

## Impacts

None known.

## ADR Deviations

None.

## Summary

A browser page can enter fullscreen when the user's own click asks for it. A page a controller drives can enter it only
under a bound, so a controller cannot take the screen in a loop.

## Motivation

Five places say a page may enter fullscreen on trusted input. They are UTERM-019, the review text in
`ControllerReviewText.swift`, the policy text in `ControllerPolicy.swift`, the command docs in
`BrowserApplet+Remote.swift`, and "Input" in `docs/scripting.md`. No tab allows it. `BrowserTab.makeWebView()` never
sets `isElementFullscreenEnabled`, and WebKit leaves it off. A page's `requestFullscreen()` is refused for the user's own
click too.

The one-line fix is to turn the preference on. It ships an unbounded path. A controller could loop `requestFullscreen()`
and take the screen back after every Esc. ADR-14 P15 says every effect a program can use carries a bound. UTERM-075 says
a path added later takes the kind of its effect.

Reading the code on 2026-12-10 turned up more than the preference.

- A user's click and a controller's click both reach `BrowserWebView.mouseUp` and fire the same `onMouseUp`. Nothing in
  the tab can tell them apart. `SynthesizedEvents.contains` marks a controller's event, and `mouseUp` does not check it.
- WebKit has no hook that vetoes a fullscreen request before it starts. The bound has to charge after the page enters
  and leave fullscreen when the budget refuses.
- The host's `applet(_:take:for:move:)` gate charges a turn when `move` returns true, and refuses when none is left. A
  charge with `move` returning true needs no new host method.
- The fix needs the command's budget source carried from a click and from `run-gesture-script` into the tab, with a bound
  on how long it stays valid.
- Not checked: whether WebKit moves the `WKWebView` into its own window while it is fullscreen. If it does,
  `BrowserView.show(page:)` and a tab's view drop call `removeFromSuperview` on a view WebKit holds. The pane's
  constraints would be lost, and `hasFocus` would read false.
- Not checked: which public call leaves element fullscreen from the host.

The same attribution gap is the open bug `20261207-controller-click-opens-pop-ups-with-no-budget`. The two may share one
mechanism.

The bug is filed as `spec/bugs/20261206-page-fullscreen-is-promised-and-never-enabled.md`.

## Design Decisions (Settled)

None yet.

## Design Decisions (Open)

### Does a page get fullscreen at all?

Candidates, with "no change" first:

- Leave it off, and take the word out of the five places. The review text stops naming a power the page never gets.
  This withdraws what UTERM-019 settled.
- Turn it on, under the bound the next questions settle.

### How does a controller-caused entry meet P15?

- Charge an Opening turn on entry, and exit when the budget refuses. This follows `place-window`, which pays an Opening
  turn before it goes full screen.
- Charge a new kind. It is a public and wire change to the budget kinds, which the other options avoid.
- Allow it for the user's own input only, and refuse it after a controller's input. A controller never gets page
  fullscreen, so the five texts say so.
- Enable it and record a deviation from P15. This keeps the unbounded loop.

### How does the tab tell a controller's click from the user's?

- Check `SynthesizedEvents.contains` in `BrowserWebView.mouseUp`, and carry the command's budget source into the tab for a
  bounded time. The pop-up bug can share it.
- Fix the pop-up bug first as its own change, then build on it.

### How does a controller's run-gesture-script count?

- Treat it like a click, with the same carried source and the same bound.
- Leave it unbounded for now, and say so. This keeps a hole in the bound.

## Risks

- **WebKit moves the web view while it is fullscreen** — likelihood: unknown, impact: high. Mitigation: a hand check that
  enters fullscreen, selects another tab, closes the tab, and resizes the pane after exit, with uniterm's window in
  native full screen and without.
- **Charging after entry leaves the page fullscreen for a moment before the exit** — likelihood: high, impact: low.
  Mitigation: none beyond the bound.

## Milestones

### M1: Check how WebKit holds the web view in fullscreen

**Status:** NOT STARTED

Milestones wait for the open questions above.

- A probe or hand check answers where the web view lives in fullscreen and which public call leaves it.

## Decision Log

- 2026-12-10: Drafted from the bug file after a triage run. The user chose to open a proposal over fixing it now, after
  the first estimate of one trivial decision proved wrong.

## References

- `spec/bugs/20261206-page-fullscreen-is-promised-and-never-enabled.md`
- `spec/bugs/20261207-controller-click-opens-pop-ups-with-no-budget.md`
- UTERM-019: trusted input carries user activation
- UTERM-075: the controller budget
- ADR-14: a controller controls what it opened
