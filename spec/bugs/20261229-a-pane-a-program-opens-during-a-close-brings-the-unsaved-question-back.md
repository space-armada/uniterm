# A pane a program opens during a window close or a quit brings the unsaved question back

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31. See "Fix, 2026-12-31".
**Estimate:** medium; no open design decisions. See "Decided 2026-12-31" and "Triage after the decision, 2026-12-31".
**Purpose:** no program may hold the user at an unsaved question without limit, per ADR-15 C3
(`spec/adr/ADR-15-program-actions.md:28`), ADR-14 P15 (`spec/adr/ADR-14-controller-authority.md:67`), and the doc comment
on `UnsavedSettlement` (`AppletKit/UnsavedSettlement.swift:48`).
**Reach:** a quit, and by a second reading a window close too. A program the user ran, with the powers to open a pane
and command it, opens a remote-controlled map pane and sends `add-pin` before the close or the quit ends. In a quit,
it opens the pane in a window other than the one asking. In a window close, it opens the pane after the user answers
Save and before the wait for the saves shows its sheet. Traced, not run. See "Critique 2026-12-30", which corrects
"Triage, 2026-12-30" on the window close.
**Observed:** 2026-12-29, in the reach check of the fix for
[20261222-a-program-that-keeps-editing-a-map-holds-a-close-or-a-quit-at-its-question](20261222-a-program-that-keeps-editing-a-map-holds-a-close-or-a-quit-at-its-question.md)

## Observed

A window close or a quit asks about unsaved map pins, and a program's edits to the maps it covers are refused while it
asks. A map pane the program opens while the question is up is not covered yet. The program can add a pin there. The
close then finds the new pane's unsaved pin and asks again. The new pane is covered from that second question on, so
each further question takes one more new pane.

ADR-14 P15 says no program may hold any part of the user's attention without limit.

## Cause

`UnsavedSettlement.run` in `Packages/UnitermKit/Sources/AppletKit/UnsavedSettlement.swift` tells the parties they are
settling in `beginSettling`, right before each question. It reads the parties again on each pass, so a pane opened
after a question is told only before the next one. An edit there in between is accepted, and is unsaved work on the
next pass.

A program's opens are bounded by the opening budget in `ProgramBudget`, which the reach check read as six turns and
then one every ten seconds. So the questions come at that rate at most, with no limit on their number.

## Repro

Not run. A package test could settle a window with one unsaved map, and have each question open a new map pane through
the host and send it `add-pin`, then count the questions.

## Fix

One design call: what covers a pane that did not exist when the question was asked.

- Have the window tell a new applet that it is settling when it is made during a settlement. The settlement would need
  to say when it starts and ends, and the window would need to keep that.
- Refuse a program's opens in a window while its close or the quit asks. This delays an allowed action that ADR-15 C3
  does not cover, so it needs a carve-out of its own.
- Keep it. The opening budget bounds the rate, and each question shows a pane the user can see being opened.

## Workarounds

Cancel the close, revoke or end the program, then close again.

## Triage, 2026-12-30

Traced, not built or run. The quit half holds. The window-close half of "Observed" does not.

**A window close.** The question is a sheet on the closing window (`WindowKit/CloseConfirmation.swift:278`). A program's
open into a window with a sheet is refused: `open-pane` (`WindowKit/WindowScripting.swift:659` and `:760`), `open-tab`
(`:880`, `:913`), `open-file` (`:1048`, `:1214`), and a layout (`MainWindowController.publish`, line 1574). So no new
pane appears in the closing window. `open-window` and a program's first pane can make a new window, which the close
does not cover. A window that is not visible gets a modal alert and no sheet. No way to close such a window was traced.

**A quit.** `WindowSet.shouldQuit` covers every window (`WindowKit/WindowSet.swift:281`), and its sheet is on the active
window alone. Another window has no sheet, so `open-pane` succeeds there. A program with no window also gets a new one,
through `openFirstPane` or `open-window`. `UnsavedSettlement.run` tells the new pane it is settling only at the next
question (`beginSettling`, line 188), so a pin added before then brings one more question.

**The bound.** Each further question needs another new pane, because a pane already told refuses edits in every tab.
The bound the code shows is the opening budget, six turns and then one every ten seconds
(`StatusKit/ProgramBudget.swift:20`). One program and a prompt user get about six or seven repeats, not repeats without
limit. "No limit on their number" under "Cause" was not shown.

**The repro above.** A package test with a stub confirmer attaches no sheet, so a window-close version would pass the
open that the app refuses. A regression test needs a quit with two windows.

**Recorded decisions.** None settles this call. Searched `spec/adr/` and the Decision Logs under `spec/proposals/`.
ADR-15 C3 covers a program's change to unsaved work while the user is asked, and says nothing of a new pane. The fix of
the related bug records that the user chose the refusal on 2026-12-29, and files this case apart. The `UnsavedSettlement`
doc comment says "A party that appears during the run is told at the next question" (line 50). It is a code comment, not
a decision, and a fix changes it. No test asserts that behavior: `UnsavedSettlementTests` and `MapEditCommandTests`
cover panes that exist at the first question. UTERM-040 accepts that a program leaves panes unsaved
(`spec/proposals/UTERM-040-program-map-pins-edit-the-map.md:523`, autonomous), which is not this call.

**Estimate.** Medium. The options under "Fix", ranked:

1. Tell an applet it is settling when it is made during a settlement. Recommended. It covers every way a pane appears,
   delays no open, and stays inside ADR-15 C3. The settlement has to hold the new party, so that the end of the run
   releases it. `UnsavedSettlement`, `WindowSet`, `MainWindowController`, and tests.
2. Refuse a program's opens in every window while the quit asks. One window already refuses them while its sheet is up,
   so this extends that to the others. The existing refusal, "the window is waiting for an answer to a question", would
   not be true of a window with no question, so its wording is part of the call.
3. Keep it. The bug stays, limited by the opening budget and by room. ADR-14 P15 counts a limit on how often a program
   acts as a bound, so whether this needs a carve-out is part of the call.

## Critique 2026-12-30

A second reading upheld the report, and found the triage above wrong to drop the window close. All of it is from
reading the code. Nothing was run.

A window close is reached. A program's opens are refused only while a sheet is attached, and a close has a stretch with
none:

- The user answers Save, so the question's sheet ends and the saves run.
- `awaitSaves` waits up to 300 ms before it shows its own sheet, in `MainWindowController+SaveWait.swift`, near line 34.
- A program's `open-pane` can pass the check at lines 659 and 760 of `WindowScripting.swift` in that stretch, and
  `add-pin` works, since the new pane has not been told it is settling.
- When the save ends, `run` loops, finds the new pin, and asks again.

A refused open throws before `windows.spend`, so a program that retries until the stretch comes spends no turns on the
refusals. Don't Save opens no such wait. Not checked: how long the old sheet stays attached, and whether a real save
lasts long enough to matter.

So the title and the index row, which say "a window close or a quit", are right, and a fix has to cover both.

On the options under "Estimate" above:

- Option 1, telling an applet it is settling as it is made, covers both cases and ranks first. Refusing the edits of a
  clean new pane matches lines 445-458 of `Applet.swift`, which already cover a tab opened meanwhile.
- Option 2 as worded, refusing a program's opens while the quit asks, leaves the window close as it is. It has to key
  on the settlement, and not on a sheet or on the quit.
- Option 3 stays arguable and is not by design. ADR-14 P15 counts how often a program acts as a bound, and also bars
  holding the user's attention without limit.

The limit from room in the windows is doubtful. With a sheet on the window that was last key, a program's first pane
opens a new window, from line 814 of `WindowScripting.swift`. "First" is counted for a connection, at line 84, so a
program that connects again may avoid the limit. Whether a new connection needs approval again was not checked.

The size stays medium. The tests need a quit with two windows, and a window close answered Save with a slow save.

## Decided 2026-12-31

The user answered on 2026-12-31: a pane made while the question is up is told at once that a close is under way, so it
refuses a program's edits. That covers a quit and a window close alike, and delays no open.

No design call is left open here.

## Triage after the decision, 2026-12-31

Traced, not built or run. `UnsavedSettlement.run` still tells parties only right before a question, so the bug stands.

**Shape of the fix.** It reuses `Applet.setSettlingUnsavedWork`, which already counts and which the end of the run
takes back.

- Only a settlement whose parties would include the new pane tells it: the closing window's for a window close, and
  every window's for a quit. A pane outside those cannot bring the question back.
- It is told from the first question until the run ends, saves included, as every other party is.
- Every pane reaches its window through `bindHost`, from the loop in `MainWindowController.init` or from
  `onAppletPlaced`. A window opened during a quit is bound in `init`, before `WindowSet` registers it, so the quit has
  to cover it at registration.

**Files.** `AppletKit/UnsavedSettlement.swift`, with its doc comment on a party that appears during the run.
`WindowKit/MainWindowController.swift` and `WindowKit/WindowSet.swift`. Tests in `UnsavedSettlementTests` and
`UnsavedWorkTests`: a quit with two windows, and a window close answered Save with a slow save.

## Fix, 2026-12-31

A pane made while a close of its window or a quit asks about unsaved work now refuses a program's edits at once, and the
saves the user chose are covered too. The program's edit is refused with the words that say to try again, and no further
question comes from it. No open is delayed. A user's own edits are still accepted and asked about.

`UnsavedSettlement` tells new parties through `settleNewParties`, which does nothing outside the span from the first
question to the end of the run, and releases each one once. `MainWindowController` calls it as it binds a pane, for the
window's own close. `WindowSet` calls it for a quit, at each bind and as it takes a new window.

Files, all under `Packages/UnitermKit/`:

- `Sources/AppletKit/UnsavedSettlement.swift`
- `Sources/WindowKit/MainWindowController.swift`
- `Sources/WindowKit/WindowSet.swift`
- `Tests/AppletKitTests/UnsavedSettlementTests.swift`
- `Tests/WindowKitTests/UnsavedWorkTests.swift`
- `Tests/WindowKitTests/FakeApplet.swift`
