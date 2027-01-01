# Three sets of buttons refuse keyboard focus, so Tab cannot reach them

**Status:** fixed 2026-12-31. "Cancel" and the profile button each have a command. Tab's reach moved to
[UTERM-094](../proposals/UTERM-094-reach-a-panes-buttons-with-tab.md).
**Fixed:** 2026-12-31
**Estimate:** medium for the two commands decided on 2026-12-31; open design decisions: the profile command's title,
and its place in the menu. How Tab reaches a pane's buttons is UTERM-094's to design. Traced 2026-12-31: neither
command exists yet.
**Observed:** 2026-12-24
**Purpose:** a button is reachable by Tab under keyboard navigation, and one that refuses focus has a menu command
(`docs/interface-guidelines.md`, "Keyboard Focus", lines 34-46). "Cancel" stops a pending capture
(`spec/proposals/UTERM-054-screenshot-a-pane-or-tab.md`, lines 643 and 672). The profile button shows which profile
the pane uses (`spec/proposals/UTERM-005-browser-applet.md`, lines 883-888).
**Reach:** a user who has keyboard navigation on, or works without a pointer, and takes a screenshot of a pane or
opens a browser pane. Neither "Cancel" nor the profile button has a command.

## Observed

Found by a survey of the built-in applets against ADR-17, principle P1. The ADR is
`spec/adr/ADR-17-interface-consistency.md`, and its status is accepted.

With keyboard navigation turned on in macOS, Tab moves to each control in turn. Three sets of buttons are skipped:

1. The browser's toolbar buttons: back, forward, reload, profile, and content blocking.
2. The file explorer's buttons under a folder it cannot open: "Back", "Enclosing Folder", and "Go to Home Folder".
3. The "Cancel" button on a pane while a screenshot of it is being taken.

Apple's Human Interface Guidelines ask that every control be reachable by keyboard. An ordinary button takes
keyboard focus, and these do not.

The third set matters most. No menu command and no key cancels a screenshot, so a keyboard-only user appears to have
no way to cancel one. The browser's profile button has no command either.

## Cause

Paths are under `Packages/UnitermKit/Sources/`.

- `BrowserApplet/BrowserView.swift`, `makeButton`, lines 689-702: line 699 sets `refusesFirstResponder = true`.
  All five toolbar buttons are made by it (lines 13-36). No comment gives a reason.
- `FileExplorerApplet/FileExplorerView.swift`, lines 149-157: the three buttons are `PaneActionButton`.
  `AppletKit/PaneActionButton.swift`, line 13, sets `refusesFirstResponder = true`. Its doc comment says a key typed
  at the pane must never press the button. That rule comes from the waiting view. The three buttons show with the
  failure message, while the listing is hidden (lines 248 and 270-274). The pane's own view then holds the keyboard
  (lines 48 and 332-336), and it handles no key. No content is there whose keys the buttons would take.
  `FileExplorerApplet/FileExplorerCommands.swift`, lines 19-31, has a command for each of the three.
- `WindowKit/PaneFrameView.swift`, line 650: `captureCancelButton.refusesFirstResponder = true`. The doc comment on
  lines 487-488 says the button never takes the keyboard focus, and gives no reason. Only this button runs
  `onCancelCapture` (lines 994-996). `cancelScreenshot` in `WindowKit/MainWindowController+Screenshots.swift`, line
  54, is reached only through that callback. `WindowKit/Commands/StandardCommands.swift`, lines 133-138, lists six
  commands that take a screenshot and none that cancels one.

Other buttons refuse keyboard focus and say why. They are not part of this bug:

- `AppletKit/DirectoryWaitingView.swift`: keys typed for a share must never run in the home folder.
- `FileExplorerApplet/PathBarView.swift`: its doc comment says no button takes the keyboard, and that Back and
  Enclosing Folder are in the File Explorer menu.
- `FileExplorerApplet/DragRefusalPopover.swift`: the popover would take the pane's keyboard, and Escape and Return
  with it.
- The palette's remove-filter button in `WindowKit/CommandPaletteView.swift`: the field keeps the keyboard while the
  user clicks the button.
- The history panel's filter and loss buttons in `WindowKit/HistoryPanelView.swift`: they take focus once the panel
  takes the keyboard.

## Repro

Turn on keyboard navigation in System Settings, under Keyboard. Open a browser pane and press Tab from the address
bar.

Expected: focus moves to a toolbar button, and Space presses it.

Actual: focus skips every toolbar button.

For the third set, start "Save Full Page Screenshot As…" on a long page, then try to cancel it without the pointer.

Expected: Tab reaches "Cancel", or a command cancels the screenshot.

Actual: neither does.

## Fix

Chosen fix, 2026-12-24: the three sets take keyboard focus, as ordinary buttons do.

It needs two design calls:

- What becomes of `PaneActionButton` once the file explorer's three buttons stop using it. The waiting view still
  makes its added buttons with it (`AppletKit/DirectoryWaitingView.swift`, `addAction`, line 51), so it keeps one
  user. The options are to make the three buttons plain buttons and leave the class to the waiting view, or to give
  the class a way to take focus.
- Whether cancelling a screenshot also gets a command. The options are a command, which the menu and the palette
  then show, or the button alone.

## Chosen fix

Chosen 2026-12-24: the browser's toolbar buttons, the file explorer's three buttons, and the screenshot's "Cancel"
button take keyboard focus like ordinary buttons.

- The second design call is settled: cancelling a screenshot also gets a command, Cancel Screenshot. The menu and the
  palette show it while a capture is running.
- The browser's profile action also gets a menu command.
- The first design call, what becomes of `PaneActionButton`, is not settled here.

A capture is not modal. It runs in the background with a time limit. A second capture of the same pane is refused until
the first ends or is cancelled.

## Verified 2026-12-29

### Dropping the refusal is not enough

Run in the app in the test VM, with a temporary UI test and keyboard navigation turned on for the app.

- As shipped, Tab from the address bar reached no toolbar button.
- With `makeButton` not refusing focus, a browser pane restored at launch let Tab reach the buttons.
- With the same change, a browser pane opened from the launcher still did not. Tab stayed on the address bar.

A temporary package test showed why. A view added after its window is shown is not in the window's key view loop.
The window's `autorecalculatesKeyViewLoop` is false, and nothing in the repo calls `recalculateKeyViewLoop`. After
that call, Tab reached the buttons. So the fix also needs a way to keep the loop current. The same likely holds for
every button in a pane opened after its window. Only the browser toolbar was run.

The chosen fix above does not cover this. It also predates a fourth button. The file explorer's "Try Again" is now a
`PaneActionButton` too.

### Is it a bug?

Yes for "Cancel" and the profile button. `docs/interface-guidelines.md`, "Keyboard Focus", says a button that refuses
focus and has no menu command locks out a keyboard user. Neither has a command. Neither was run in the app.

- "Cancel": a capture ends by itself after 10 seconds (`ScreenshotService.defaultTimeBound`), and closing the pane
  ends it. So the harm is small. A terminal or a web page takes Tab for itself, so from there only a command helps.
- UTERM-054 says "Cancel never takes the keyboard focus", and `ScreenshotCommandTests` asserts
  `refusesFirstResponder`. The guideline is newer. A fix changes both or keeps the refusal and adds only the command.

Not clear for the browser's back, forward, reload, and content blocking buttons. Each has a menu command, and they sit
beside an address bar and a page that hold the keyboard. That is the guideline's first case for refusing. Only the code
comment that names the case is missing.

Weak for the file explorer's buttons. Each has a command, so nobody is locked out. No content beside them holds the
keyboard, so the first case does not fit, and a press does no harm, so the second does not either.

### Decisions still open

1. How Tab reaches a pane's buttons: the window recalculates its loop, or each pane wires its own. This also sets
   whether Tab moves from one pane into another.
2. Whether the browser's four buttons take focus, or keep refusing under the first case with a comment.
3. The title and menu place of the profile command. "Cancel Screenshot" is recorded above.
4. What becomes of `PaneActionButton`, and whether "Try Again" changes with the other three.

## Triage 2026-12-30

Checked by trace, with no build or run. Of the files named under "Cause", only `PaneFrameView.swift` has a commit
since the 2026-12-29 run. The refusal is now on line 643, the button is declared on line 485, and `cancelCapture` is
on lines 911-913. Nothing in the sources calls `recalculateKeyViewLoop`.

One statement under "Fix" is out of date. The waiting view is not the only other user of `PaneActionButton`. The data,
map, and text viewers make their "Try Again" buttons with it, and the map viewer its "Reload" button.

### Recorded choices

The "Chosen fix" lines, in both places, cite no answer from the user. Who made these choices is not confirmed. No
entry in a Decision Log under `spec/proposals/` or in an ADR under `spec/adr/` was found for any open call.

| Call | Recorded choice |
|------|-----------------|
| How Tab reaches a pane's buttons | none |
| Whether the browser's four buttons take focus | "take keyboard focus like ordinary buttons" |
| Whether cancelling a screenshot gets a command | "Cancel Screenshot", shown while a capture runs |
| The profile command's title and menu place | a command, with no title or place |
| What becomes of `PaneActionButton` | "not settled here" |

### Present behavior that is written down or tested

- `spec/proposals/UTERM-054-screenshot-a-pane-or-tab.md`, lines 672-673: "Cancel never takes the keyboard focus."
  This is an As built note.
- `Packages/UnitermKit/Tests/WindowKitTests/ScreenshotCommandTests.swift`, line 202, asserts that "Cancel" refuses
  focus.
- `Packages/UnitermKit/Tests/MapViewerAppletTests/MapDiskReadTests.swift`, line 1209, and
  `Packages/UnitermKit/Tests/AppletKitTests/DirectoryWaitingViewTests.swift`, line 129, assert that a
  `PaneActionButton` refuses focus. A change to the class's default reaches both.
- `spec/proposals/UTERM-005-browser-applet.md`, lines 1612-1621, records the user's choice of an icon button with a
  popover for the profile. It says nothing about focus or a command.
- `FileExplorerApplet/FileExplorerView.swift`, lines 162-163, justifies the refusal of "Try Again" under the
  guideline's first case. A fix that changes the three buttons beside it has to keep or drop that reason.

## Critique 2026-12-30

A second reading upheld the report for two of the buttons, by reading the code. Nothing was run.

"Cancel" and the profile button are the bug. Neither has a command, so a user without a pointer cannot reach them.

- `cancelScreenshot` runs only through `onCancelCapture`, at lines 33 and 54 of
  `MainWindowController+Screenshots.swift` and line 203 of `ProgramCapture.swift`. `StandardCommands.swift`, lines
  133-138, has no cancel command. A second capture tells the user "Cancel it first.", at line 50 of the first file. The
  harm ends after 10 seconds, the limit at line 111 of `ScreenshotService.swift`.
- `BrowserCommands.swift` has no profile command, and only the popover shows the profile's explanation.

The other seven lock nobody out. The browser's four have commands, at lines 47-68 of `BrowserCommands.swift`, and the
file explorer's three do too, at lines 19-31 of `FileExplorerCommands.swift`. They fit the guideline's first case. Only
the comment that says so is missing from the browser's.

The line in UTERM-054 and the assertion in `ScreenshotCommandTests.swift` cover the refusal of focus. Neither covers
the missing command.

On how Tab reaches a pane's buttons: no source calls `recalculateKeyViewLoop`, and none sets
`autorecalculatesKeyViewLoop`. `FormPanelView.swift`, lines 254-266, and `HistoryPanelView.swift`, lines 422-424, wire
their own loops. A loop for the whole window also decides whether Tab crosses panes, and it reaches buttons outside
this report, such as the exec strip's at line 619 of `PaneFrameView.swift`.

One design call the lists above leave out: where the keyboard goes when a focused "Cancel" disappears. The pill hides
when the capture ends, at line 898 of `PaneFrameView.swift`, and nothing there hands the focus back. It arises only when
"Cancel" takes focus. The loss of focus is likely and was not run.

One thing is already recorded. A cancel ends both the user's captures and a program's, per the As built note at lines
978-979 of UTERM-054. `cancelAll` and `isPending(window:pane:)` support a command with that reach.

The whole fix is large. It crosses WindowKit, AppletKit, and two applets. The two commands alone end the lockout and are
a medium change or less. They leave Tab's reach open, so whether to split is the user's call.

## Decided 2026-12-31

The user answered on 2026-12-31: two commands are added now, Cancel Screenshot and a command for the browser's profile,
which ends the lockout. A proposal then designs how Tab reaches a pane's buttons.

Still open for the two commands: the profile command's title and its place in the menu. The proposal is
[UTERM-094](../proposals/UTERM-094-reach-a-panes-buttons-with-tab.md).

## Critique 2026-12-31

A second reading of the code upheld the report for the two missing commands. It ran nothing. It found no decision
beyond the two that are open, the profile command's title and its menu place. The two answers are linked, so they are
asked together.

- For the Browser menu: Toggle Content Blocking, Back, and Forward are there. For the View menu: Reload is there, and
  so is the text viewer's Show Contents. In the View menu the applet is no longer named by the menu, which gives "Show
  Browser Profile" some weight there.
- Cancel Screenshot is dimmed, not absent, when no capture is pending. "A command that does not apply is disabled and
  never absent", per the doc comment above `testTheFileMenuOffersTheScreenshotCommandsForATerminal` in
  `UITests/TerminalUITests.swift`.
- Cancel Screenshot is its own command, not one built with `screenshot(...)`, whose availability is "the applet can
  capture". It needs a pending-capture check on the command context.
- The command ends a program's capture as well as the user's, as the button does.
- `Tests/AppletCatalogTests/BrowserCommandsTests.swift` is the place to pin the profile command's title and menu.
- The two commands are independent, and can land as two changes.
- Once they land, this file says that the lockout is fixed and that Tab's reach has moved to UTERM-094. Its Repro
  describes Tab skipping the buttons, which the commands do not change.

## Decided 2026-12-31, on the profile command

The user answered on 2026-12-31: the command is titled "Show Profile", and it sits in the Browser menu. No design call
is left open for the two commands. Tab's reach stays with UTERM-094.

## Fix note, 2026-12-31

The lockout is fixed. A user without a pointer can now do what both buttons do.

- **Cancel Screenshot** is in the File menu and the palette, with no default key. It is dimmed unless the target pane is
  capturing. It ends a program's capture as well as the user's, as the button does.
- **Show Profile** is in the Browser menu and the palette, with no default key. It opens the profile button's popover,
  which takes the keyboard, and Escape closes it. A popover that already shows stays open.

Files, under `Packages/UnitermKit/`:

- `Sources/WindowKit/Commands/Command.swift` and `StandardCommands.swift`
- `Sources/BrowserApplet/BrowserCommands.swift`, `BrowserApplet.swift`, `BrowserView.swift`, and `ProfilePopover.swift`
- `Tests/WindowKitTests/ScreenshotCommandTests.swift` and `ProgramCaptureTests.swift`
- `Tests/AppletCatalogTests/BrowserCommandsTests.swift`
- `Tests/BrowserAppletTests/BrowserProfileCommandTests.swift`

The new tests failed before the fix for the missing commands. The package classes they reach pass in the test VM. No UI
test was run for this change.

The buttons themselves are unchanged, so the Repro above still shows Tab skipping them. UTERM-094 carries what is left:

- how the Tab order is kept current in a pane opened after its window, and whether Tab crosses panes;
- whether the browser's toolbar buttons, the File Explorer's buttons, and "Cancel" take focus or keep refusing it;
- the code comment that names the case for each button that keeps refusing;
- what becomes of `PaneActionButton`.
