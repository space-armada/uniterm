# Review screenshots change between two runs of the same uniterm

**Status:** open. [UTERM-097](../proposals/UTERM-097-hold-review-screenshots-still.md) carries the open points.
The two names of "Decided 2026-12-31" are fixed apart from it.
**Purpose:** a retake should change only the pictures whose look changed, per "Take the review screenshots" in
`.claude/skills/hand-checks/SKILL.md`, lines 124 to 131, which ends "make the test hold still".
**Reach:** anyone who retakes the review screenshots with `/hand-checks`. `collect-reviews.py` writes each picture with a
changed pixel, and that person then has to look at each difference.
**Harm:** a real change is lost among about 100 false ones, and each retake adds pictures to git that show nothing new.
**Estimate:** large. Open design decisions: how to treat window and process IDs, how to hold the text cursor still, and how
to know a map has settled.

## Observed

On 2026-12-30, two full retakes in the UI-test VM took 230 pictures each. 100 of them were not the same, pixel for pixel. The counts by group are in
[the report](../reports/20261230-review-screenshots-in-the-ui-test-vm.md).

## Cause

These were seen in the pictures. Only a sample was looked at.

| What changes | Example |
|---|---|
| The port of a test's local web server | `127.0.0.1:49244`, then `127.0.0.1:49242`, in `browser-pause-card` |
| IDs that are new on each launch | The Window row in `pane-inspector` |
| Random names a test gives its files | `6E3E69CE.sh` in `uterm-047-m1-script-labels-in-history` |
| Process IDs | `PID 3222` in `uterm-042-m1-badge-controller-items-look` |
| The text cursor, partway through its fade | The address field in `browser-blocking/subscribe-sheet` |
| Live map content | A landmark that had faded in only once, in `uterm-008-m2-pin-look-flavors` |
| The window behind uniterm | The VM's own Terminal, in `uterm-009-m2-nested-cell-popover` |
| A repeated prompt | See [20261230-a-narrowed-terminal-sometimes-repeats-its-prompt](20261230-a-narrowed-terminal-sometimes-repeats-its-prompt.md) |

## Repro

Run the tests of `browser-pause-card` twice. Collect the first run into a clone of the content folder, and commit it there.
Collect the second into the same clone. `collect-reviews.py` lists the pictures that changed. None should.

## Fix

Partly fixed by "Keep the login time out of the UI-test VM's terminals". The report also names "Show one fixed folder in
the waiting tab's review screenshot". No ref in this checkout holds a commit with that subject, and
`makeFolder` in `UITests/DirectoryWaitUITests.swift` still names the folder with a new UUID. So the waiting tab's picture
still has to be fixed.

- **Ports, names, and IDs:** give each review test fixed values where it can choose them. A window ID and a process ID come
  from uniterm and macOS, so those need a design call: a debug hook that shows a fixed value, or leaving them to differ.
- **The cursor:** hold it steady while a review picture is taken.
- **The window behind:** hide the VM's other apps before a review picture is taken.
- **Maps:** wait for the map to settle. Apple can still change its map, so a person should always look at these.

Do not skip pictures by a count of changed pixels. The cursor changed 128, and a real border could change as few.

## Triage, 2026-12-31

No new run was made, because both test VMs were busy. The recorded runs stand, and the test sources still produce a new
value on each run:

- `UITests/BrowserFixtureServer.swift`, `UITests/BrowserPageUITests.swift`, and `UITests/RequestLogServer.swift` listen on
  port 0, so macOS picks the port.
- `scratch` in `UITests/UnitermUITestCase.swift` holds a new UUID for each test. Script paths built from it are typed into
  terminals. Some tests add another UUID to the name.
- `MarkerUITests` keeps a picture of a menu item that it asserts holds a process ID.

The cursor, map, and window-behind causes were not checked again. The kept pictures in `.build/reviews/` are from one run
each, so they compare nothing.

### Design decisions

- **Window and process IDs:** open. A Debug-only test hook could show fixed values, as `App/StalledDirectoryTestHook.swift`
  does for a stalled folder. It keeps every pixel compared, but it must cover each place that shows an ID. A test could
  instead report the ID's rectangle for the collector to leave out, which hides a real change inside it. Or the IDs stay
  different, and a person looks each time. The hook is the recommendation.
- **The cursor:** open. The terminal's cursor and an AppKit text field's insertion point are drawn by different code. No
  mechanism has been tried for either.
- **Maps:** open. Taking pictures until two in a row match, within a time limit, is the likely way. It has not been tried.
- **Ports and names:** a fixed name for each test is enough. A fixed port needs a fallback for a port already in use.
- **The window behind:** the VM's guest script is the place to hide other apps. A test must not hide apps on a Mac that
  runs UI tests directly.

The check of a fix is two full retakes of the review tests in the VM, about 20 minutes of test time each, with no
difference outside what the decisions above leave to differ.

## Critique 2026-12-31

A second reading of the code, the docs, and the history upheld the report. It ran nothing. The bug needs design, and
its size is large.

Purpose. The strongest source is the tree's own control for this: `scripts/ui-test-vm-guest.sh`, lines 61-63, creates
`.hushlogin` because otherwise "every review screenshot of a terminal would differ from the one before it". The
skill's lines 124-131 do not say the Purpose line's first clause. They say that unexplained differences go to the
user, and that the test is made to hold still once the user calls a change noise. `README.md`, lines 203-214, names
the skill as the process for hand checks.

Harm. "Each retake adds pictures to git" holds only when the person keeps the noise, and the skill says to restore it
before committing. The sure harm is the person's time, and real changes hidden among false ones.

The decisions, corrected.

1. Window and process IDs are two decisions.
   - The window ID can be fixed at its source. `WindowIDSource`, at
     `Packages/UnitermKit/Sources/WindowKit/WindowIDSource.swift`, line 28, already takes an injected `draw`, and
     `WindowSet` accepts a source. A Debug-only launch variable could give a fixed epoch from `App/`, set only for
     review tests. The inspector then shows the window's real ID, with no special case in what is shown. A relaunch
     under a fixed epoch repeats IDs, which the type's doc says does not happen.
   - macOS owns the process ID, so a hook could only show a false one. `UITests/MarkerUITests.swift`, line 258,
     asserts that the menu title holds " PID ", so a substituted text would partly test the hook. The choice is a
     false PID, a rectangle the collector ignores, which fails when the digit count changes the menu's width, or a
     person looking. The user decides.
   - A hook that replaces an input, as `StalledDirectoryTestHook` does, lets the product draw its real answer. A hook
     that replaces shown text changes the output under test.
2. The text cursor stays open. No control of the blink or the insertion point exists in the app or the UI tests.
3. Maps stay open. Two matching pictures in a row show that one run settled, not that two runs match. What happens
   when the time limit runs out, and whether maps are exempt from "None should", are undecided. This file already says
   a person should always look at maps, which is at odds with its own Repro line.
4. Ports and names.
   - A fixed port with a fallback brings the difference back, silently, in the picture the fix is for. It could fire
     in ordinary runs: `BrowserFixtureServer.stop()` returns "without waiting for the exit", so a quick next test can
     find the old server still listening. The better shape is a fixed port, a `stop()` that waits for the exit, and no
     review picture attached when the port is still taken, with the behavior checks kept. `collect-reviews.py` skips
     a check with a missing picture, so no wrong picture is kept.
   - `scratch` itself stays unique. It isolates defaults, layout, and browser data, and a fixed path could pick up
     state a crashed run left. The pattern is `scriptFile`: a unique folder with a plain visible name. Where the whole
     path shows, as in the waiting tab, that test uses a fixed folder and clears it first.
5. The window behind uniterm. The guest script acts once, before all the tests, and nothing shows that an app stays
   hidden for the whole run. Why Terminal is open is not known. `scripts/ui-test-vm-provision.sh`, lines 46-49,
   already tries to stop it reopening at login. Finding that cause comes first.
6. The list of causes is not complete. The report puts 55 of the 100 pictures under "Everything else", from a sample.
   The first step is to sort those 55 from a new pair of runs, since the logs were not kept.

Other points.

- Script paths built from `scratch` are not typed into terminals. `runInTerminal` types `sh ${UT_SCRATCH}...`. The
  names that still vary are ones a test adds, such as `notes-<UUID>` at `MessageHistoryUITests.swift`, line 825.
- No commit named "Show one fixed folder in the waiting tab's review screenshot" is in this clone, on any branch, and
  `makeFolder` still uses a UUID. The 2026-12-30 report says it landed on a local `main`, so that work may exist only
  in another clone.
- A change to `UnitermUITestCase` is a change to a shared helper, which calls for the full UI suite. Changes in single
  tests or in `UITestReviewSupport.swift` avoid that.
- The `notes-<UUID>` name and the waiting tab's folder could land ahead of the design. The bug stays open for the
  rest.

## Decided 2026-12-31, to open a proposal and fix two names

The user answered on 2026-12-31: a proposal carries the open points, starting with sorting the 55 differences from a
new pair of runs. Two names that vary for no reason are fixed now: the notes folder in `MessageHistoryUITests`, and
the waiting tab's folder in `DirectoryWaitUITests`. The bug stays open for the rest.

## Two names fixed, 2026-12-31

The two names of the decision above are now the same in every run. This supersedes what "Fix", "Triage", and
"Critique" above say about them.

- `UITests/MessageHistoryUITests.swift`: `postNotes` numbers its scripts within a test, `notes-1`, `notes-2`, and so
  on. The per-test `scratch` prefix keeps their paths apart.
- `UITests/DirectoryWaitUITests.swift`: `makeFolder` takes a name and makes `uniterm-stalled-<name>` in the user's
  temporary folder, one each for `new-tab`, `unchecked-light`, `unchecked-dark`, and `open-panel`. It first removes a
  folder or `.release` file that a crashed run left. The whole path shows in a picture, so no unique parent is in it.
  Tests run one at a time.

No test fails when a picture differs between two runs, so neither fix has a regression test, and no pair of retakes has
compared the pictures. Everything else stays open under
[UTERM-097](../proposals/UTERM-097-hold-review-screenshots-still.md).
