# UTERM-094: Reach a Pane's Buttons with Tab

**Status:** draft
**Created:** 2026-12-31
**Updated:** 2026-12-31

## Dependencies

- The two commands of "The two commands land ahead of this proposal" below. They are a fix for the bug, with no
  proposal of their own. This proposal's design starts from a tree that has them.

## Impacts

- UTERM-054 — its M1 As built says "Cancel never takes the keyboard focus." UTERM-054 is implemented, so its text is
  frozen. "The screenshot's Cancel" below decides whether that line gets a marker for a change.
- UTERM-005 — the browser's toolbar buttons. "A button beside content that holds the keyboard" below decides whether
  they take focus.
- UTERM-087 — the File Explorer's buttons under a folder it cannot open. "A button shown in place of a pane's content"
  below decides whether they take focus.
- UTERM-022 — the form panel chains its own Tab stops. "How the Tab order is kept current" below decides whether a
  window-wide order reaches it.
- `docs/interface-guidelines.md`, "Keyboard Focus" — every answer below that changes when a button may refuse focus
  changes that section in the same change.

## ADR Deviations

- None known while the questions are open. Under ADR-17 P2, an applet that needs something the app already has gets
  the standard one. An answer to "How the Tab order is kept current" that leaves each applet to chain its own Tab
  stops, with no shared piece, would need an entry here or a reason why P2 does not apply.

## Summary

With keyboard navigation turned on in macOS, Tab moves to each control in turn, and Space presses the one in focus.
In a uniterm pane, Tab does not reach every button. Some buttons refuse keyboard focus. A pane opened after its window
is shown is not in the window's Tab order at all, so Tab skips its buttons even when they would take focus.

This proposal designs how Tab reaches the buttons in a pane. It decides how the Tab order is kept current, whether Tab
moves from one pane into another, and which buttons may go on refusing focus. It also decides what becomes of
`PaneActionButton`, the shared button that refuses focus for every caller.

Two commands land ahead of it, Cancel Screenshot and a command for the browser's profile. They end the lockout of a
user who has no pointer. Once they exist, every button this proposal names has a menu command. What is left is Tab's
reach, and whether each refusal still fits the guideline.

## Motivation

The bug is
[three sets of buttons refuse keyboard focus, so Tab cannot reach them](../bugs/20261224-three-sets-of-buttons-refuse-keyboard-focus.md).
It carries a run of 2026-12-29, a triage of 2026-12-30, and a critique of the same day.

`docs/interface-guidelines.md`, "Keyboard Focus", says a button takes keyboard focus like any macOS button. A button
may refuse in two cases, and its code comment says which one applies. In the first case, the button sits beside content
that holds the keyboard, and its action is also a menu command. In the second, a key typed at the pane must never press
the button, because the press could do harm. A button that refuses focus and has no menu command locks out a keyboard
user.

Who meets it: a user who has keyboard navigation on, or who works without a pointer.

### What was run

The run of 2026-12-29 was in the app in the test VM, with a temporary UI test and keyboard navigation turned on for
the app. Only the browser's toolbar was run.

- As shipped, Tab from the address bar reached no toolbar button.
- With the toolbar buttons not refusing focus, a browser pane restored at launch let Tab reach them.
- With the same change, a browser pane opened from the launcher still did not. Tab stayed on the address bar.

A temporary package test showed why. A view added after its window is shown is not in the window's key view loop.
After a call to `recalculateKeyViewLoop`, Tab reached the buttons. Nothing in the sources calls it, and nothing sets
`autorecalculatesKeyViewLoop`. Both were checked again for this proposal, by a search of `Packages/UnitermKit/Sources`.

So dropping a refusal is not enough. The bug file says the same likely holds for every button in a pane opened after
its window. That was not run.

### What was traced

Nothing below was run in the app. Paths are under `Packages/UnitermKit/Sources/`, and each line was opened on
2026-12-31.

- The browser's toolbar buttons are made by `makeButton` in `BrowserApplet/BrowserView.swift`, lines 689-702. Line 699
  sets `refusesFirstResponder`. No comment gives a reason. Back, forward, reload, and content blocking each have a
  command, in `BrowserApplet/BrowserCommands.swift`, lines 47-68. The profile button has none.
- `AppletKit/PaneActionButton.swift`, line 13, sets `refusesFirstResponder` for every caller. Its doc comment says a
  key typed at the pane never presses it, which is the second case.
- The File Explorer makes four buttons with it, in `FileExplorerApplet/FileExplorerView.swift`, lines 149-166: "Back",
  "Enclosing Folder", "Go to Home Folder", and "Try Again". Each has a command, in
  `FileExplorerApplet/FileExplorerCommands.swift`. A comment above "Try Again" claims the first case. The other three
  have no comment.
- The view that waits for a directory makes its added buttons with it, in `addAction` of
  `AppletKit/DirectoryWaitingView.swift`. That view is the guideline's example of the second case.
- The data, map, and text viewers make their "Try Again" buttons with it, and the map viewer its "Reload" button.
- `WindowKit/PaneFrameView.swift`, line 643, makes the screenshot's "Cancel" refuse focus. The doc comment above the
  button, on lines 480-481, says it never takes the keyboard focus, and gives no reason. Only that button cancels a
  capture today. A capture ends by itself after 10 seconds, the limit at line 111 of
  `WindowKit/Screenshots/ScreenshotService.swift`.
- Two places chain their own Tab stops: `linkKeyViews` in `QuestionsApplet/FormPanelView.swift`, and `updateKeyLoop`
  in `WindowKit/HistoryPanelView.swift`. The form's comment says the window's own guess at an order depends on the
  machine's keyboard setting, so the form never leaves it to AppKit.
- A terminal or a web page takes Tab for itself. The bug file says so, and this proposal did not check it. From such
  content, Tab cannot move to a button, and only a command reaches the button's action.

### Where the bug file's readings differ

The run's notes and the critique disagree on the File Explorer's buttons. The notes of 2026-12-29 say the first case
does not fit them, since no content beside them holds the keyboard. The critique of 2026-12-30 says they fit the first
case. The code comment above "Try Again" claims the first case. "A button shown in place of a pane's content" below
asks the user which reading stands.

### Recorded choices whose maker is not confirmed

The bug file holds two "Chosen fix" passages dated 2026-12-24. They say the browser's toolbar buttons, the File
Explorer's three buttons, and the screenshot's "Cancel" take keyboard focus like ordinary buttons. The triage found
that neither passage cites an answer from the user, and found no Decision Log entry or ADR for any of these calls.
This proposal does not treat them as decisions. Each appears below as an option, marked as recorded on 2026-12-24.

## Design Decisions (Settled)

### The two commands land ahead of this proposal

Two commands are added now: Cancel Screenshot, and a command for the browser's profile. They end the lockout. This
proposal then designs how Tab reaches a pane's buttons.

The two commands are not part of this proposal. The profile command's title and its place in the menu are still open,
and they are settled with those two commands.

**Decided by:** user, 2026-12-31

## Design Decisions (Open)

The bug file's critique gives no recommendation for most of these. Where it gives a reading that points at one option,
the question says so. Nothing here is decided.

### How the Tab order is kept current

A pane opened after its window is shown is not in the window's Tab order. Something has to put it there, and keep it
there as panes open, close, and change what they show.

- **The window works out its order again.** uniterm calls `recalculateKeyViewLoop` when a window's panes or a pane's
  views change, or sets `autorecalculatesKeyViewLoop`. The run of 2026-12-29 showed that the call makes Tab reach the
  browser's buttons. One place does the work for every pane. The order comes from AppKit, so Tab then crosses panes,
  and it reaches buttons outside the bug report, such as the exec strip's. It may also replace the Tab stops that the
  form panel and the history panel chain for themselves. That was not checked.
- **Each pane chains its own stops.** Each applet's view sets its order, as the form panel and the history panel do
  today. Tab's path in a pane is then exact. Every applet has to do it, and one that does not is skipped as today. With
  no shared piece, this sits against ADR-17 P2.
- **The pane's frame chains the stops of its pane.** This option is not in the bug file. One shared piece builds the
  order for a pane from the views the pane holds, and builds it again when they change. Applets write no chaining
  code. Whether Tab leaves the pane is then a choice of its own, in the next question.

No recommendation. The bug file lists the first two and ranks neither.

### Whether Tab moves from one pane into another

Focus Next Pane and Focus Previous Pane already move the keyboard between panes, on Cmd-] and Cmd-[.

- **Tab stays in its pane.** Tab goes around the pane's stops and comes back to the first, as it does in the form
  panel. A user moves between panes with the commands above.
- **Tab crosses panes.** Tab goes on from a pane's last stop to the next pane's first. A window-wide order from AppKit
  behaves this way. A pane whose content takes Tab for itself, such as a terminal, would end the walk, since Tab never
  leaves it.

No recommendation. The bug file says only that the answer to the question above also sets this one.

### A button beside content that holds the keyboard

The browser's toolbar is the case in the bug report. Its buttons sit beside an address field and a page, and every one
has a command once the profile command exists. The same question holds for any such button.

- **It keeps refusing focus, and its code comment names the first case.** The guideline allows this today. The field
  and the page keep the keyboard, and the commands reach each action. Tab then never stops on these buttons.
- **It takes focus like any macOS button.** This is the choice recorded on 2026-12-24, whose maker is not confirmed.
  Tab reaches each button from the field. It needs the Tab order of the first question.

The notes of 2026-12-29 and the critique both read the browser's buttons as fitting the first case, with only the
comment missing. That reading points at the first option. It is a recommendation from the bug file's critique, and it
is not a decision.

### A button shown in place of a pane's content

Some buttons show only while the pane's content does not: under a folder that cannot be opened, or beside the reason a
file could not be read. Nothing beside them takes keys. The bug report names the File Explorer's buttons. The viewers'
"Try Again" buttons and the map viewer's "Reload" may be the same kind. This proposal did not check where each of
those shows.

- **It takes focus.** The guideline's first case needs content that holds the keyboard, and there is none. A press does
  no harm, so the second case does not fit either. This is the reading of 2026-12-29, and for three of the File
  Explorer's buttons it is the choice recorded on 2026-12-24, whose maker is not confirmed. "Try Again" is not among
  those three, and the comment above it would go.
- **It keeps refusing focus under the first case.** The pane's own view counts as the content that holds the keyboard.
  This is the critique's reading, and the comment above "Try Again" already claims it. Each button's command still
  reaches its action. The guideline's wording would change to say that a pane with no content counts.

No recommendation. The two readings in the bug file disagree, as "Where the bug file's readings differ" says.

### What becomes of `PaneActionButton`

The class refuses focus for every caller, and its doc comment gives the second case as the reason. Only the view that
waits for a directory is that case. Two tests assert the refusal: line 129 of
`Tests/AppletKitTests/DirectoryWaitingViewTests.swift`, and line 1228 of
`Tests/MapViewerAppletTests/MapDiskReadTests.swift`.

- **The class keeps refusing, and belongs to the second case alone.** A caller whose button should take focus, or
  refuses under the first case, makes a plain button. The doc comment is then true of every caller.
- **Each caller says whether its button takes focus, and why.** The class takes the answer when the button is made:
  it takes focus, or it refuses under a named case. A caller cannot leave the reason out, which the guideline asks for
  in a comment today.
- **The class takes focus, and the waiting view sets the refusal itself.** The default is then the guideline's default.
  Both tests above change.
- **Nothing changes but the comments.** Each caller gets a comment that names its case. The class's doc comment still
  claims the second case for callers that are not.

No recommendation. The bug file leaves this call "not settled here". Which options remain depends on the two questions
above.

### The screenshot's Cancel

Once Cancel Screenshot exists, "Cancel" has a command. It sits over a pane whose content holds the keyboard.
UTERM-054's As built note says it never takes the keyboard focus, and line 202 of
`Tests/WindowKitTests/ScreenshotCommandTests.swift` asserts that.

- **It keeps refusing focus, and its comment names the first case.** The command cancels the capture. The note in
  UTERM-054 and the test stay as they are.
- **It takes focus like any macOS button.** This is the choice recorded on 2026-12-24, whose maker is not confirmed.
  The note in UTERM-054 gets a marker for a change by the user, and the test changes. From a terminal or a web page,
  Tab still cannot reach it, so the command stays the way in. This option also opens the next question.

No recommendation. The critique says a fix "changes both or keeps the refusal and adds only the command", and ranks
neither.

### Where the keyboard goes when a focused button goes away

This arises only where a button that can disappear takes focus. The screenshot's "Cancel" is the case in the critique.
The pill hides when the capture ends, in `refreshCapturePill`, and nothing there hands the focus back. The critique
calls the loss of focus likely. It was not run.

- **The keyboard goes back to what held it before the button took it.**
- **The keyboard goes to the pane's content.**
- **The question does not arise**, because no such button takes focus.

No recommendation. The critique names the call and offers no answer.

### Whether a button that Tab cannot reach from its pane's content needs a command

This would add a rule the guideline does not have, so it is an addition to this proposal's scope. Today the guideline
asks for a menu command only of a button that refuses focus. A button that takes focus, in a pane whose content takes
Tab for itself, is just as far from a user without a pointer.

- **No addition.** The guideline stays as it is. Such a button is reached by the pointer, or by Tab when the pane's
  content gives Tab up.
- **Such a button also needs a menu command.** The guideline gains the rule. Each button it covers that has no command
  today would need one, and this proposal has not counted them.

No recommendation. The bug file notes the fact for "Cancel" and draws no rule from it.

## Risks

- **A changed default lets a key press a button that must never be pressed by key** — likelihood: low, impact: high.
  The view that waits for a directory relies on the refusal, so that keys typed for a network folder never run in the
  home folder. Mitigation: whatever becomes of `PaneActionButton`, that view's refusal stays, and the assertion in
  `DirectoryWaitingViewTests` stays with it.
- **The Tab order goes stale again** — likelihood: medium, impact: medium. The run of 2026-12-29 passed for a pane
  restored at launch and failed for one opened later. Mitigation: the regression test opens its pane after the window
  is shown, and fails on today's code for that reason.
- **A window-wide order changes Tab in places nobody looked at** — likelihood: medium, impact: medium. It reaches every
  pane and every button in the window, and only the browser's toolbar was run. Mitigation: applies only if that option
  is chosen. Its first milestone would then list each place Tab newly stops before anything else is built.
- **A test passes on a machine where it proves nothing** — likelihood: medium, impact: medium. Tab stops at a button
  only with keyboard navigation on, which is a setting of the machine. Mitigation: the UI test turns the setting on for
  the app, as the temporary test of 2026-12-29 did, and fails when it cannot.

## Milestones

None yet. The open questions decide what is built and in what order, so no plan is written here. Two checks hold
under any answer:

- A test opens a pane after its window is shown, with keyboard navigation on, and Tab reaches a button in it. The test
  fails on today's code.
- Every button that still refuses focus has a code comment that names its case, and a menu command when the case is
  the first.

## Decision Log

- 2026-12-31: The two commands, Cancel Screenshot and a command for the browser's profile, land ahead of this
  proposal and are not part of it. This proposal designs how Tab reaches a pane's buttons.

## References

- [The bug file](../bugs/20261224-three-sets-of-buttons-refuse-keyboard-focus.md), with the run of 2026-12-29, the
  triage and the critique of 2026-12-30, and the decision of 2026-12-31
- `docs/interface-guidelines.md`, "Keyboard Focus": when a button may refuse focus
- [ADR-17](../adr/ADR-17-interface-consistency.md): the same kind of thing behaves the same wherever it shows, and an
  applet uses the standard piece
- [UTERM-054](UTERM-054-screenshot-a-pane-or-tab.md): the pending capture's "Cancel"
- [UTERM-005](UTERM-005-browser-applet.md): the browser's toolbar and its profile button
- [UTERM-087](UTERM-087-file-explorer-applet.md): the File Explorer's buttons under a folder it cannot open
- [UTERM-022](UTERM-022-questions-applet.md): the form panel, which chains its own Tab stops
