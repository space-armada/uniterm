# Review screenshots change between two runs of the same uniterm

**Status:** open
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
