# UTERM-097: Hold Review Screenshots Still

**Status:** draft
**Created:** 2026-12-31
**Updated:** 2026-12-31

## Dependencies

- No proposal. Two name fixes land apart from this proposal. See "Two names are fixed apart from this proposal" below.

## Impacts

- No proposal. The work changes UI tests, the UI-test VM's scripts, and the `hand-checks` skill's collector.

## ADR Deviations

- None known while the questions are open.

## Summary

The UI tests take review screenshots, which a person judges by eye. Two retakes of the same uniterm should give the
same pictures. On 2026-12-30 they did not: 100 of 230 pictures differed. This proposal designs how each cause of a
false difference is removed, or is left for a person to look at.

## Motivation

The bug is
[review screenshots change between two runs of the same uniterm](../bugs/20261230-review-screenshots-change-between-identical-runs.md).
It carries a triage and a critique of 2026-12-31. The counts are in
[the report of 2026-12-30](../reports/20261230-review-screenshots-in-the-ui-test-vm.md).

### What was seen

Two full retakes in the UI-test VM took 230 pictures each. 130 matched pixel for pixel, and 100 did not.

| Differing pictures | Group | Cause seen |
|---|---|---|
| 25 | Map viewer | Live Apple Maps. In the one compared by eye, landmark labels faded in at different times |
| 10 | Pane inspector | In the one compared by eye, a window ID that is new on each launch |
| 6 | Narrow terminals | A repeated prompt, in one run of the two |
| 4 | A 4 by 32 pixel box | The text cursor, caught partway through its fade |
| 55 | Everything else | Mixed. A sample showed random ports, random script names, process IDs, and the VM's own Terminal behind uniterm |

Only a sample of the last group was looked at, and the logs of the two runs were not kept. So the list of causes is
not complete.

No new run was made for the triage or the critique. Both read the test sources, which still produce a new value on
each run:

- `UITests/BrowserFixtureServer.swift`, `UITests/BrowserPageUITests.swift`, and `UITests/RequestLogServer.swift`
  listen on port 0, so macOS picks the port.
- `scratch` in `UITests/UnitermUITestCase.swift` holds a new UUID for each test. `runInTerminal` types
  `sh ${UT_SCRATCH}...`, so the path itself is not typed into a terminal. The names that vary are ones a test adds.
- `MarkerUITests` keeps a picture of a menu item that it asserts holds a process ID.

### Why it matters

`scripts/ui-test-vm-guest.sh`, lines 61-63, creates `.hushlogin` because otherwise "every review screenshot of a
terminal would differ from the one before it". The `hand-checks` skill, at lines 124-131, sends unexplained
differences to the user, and has the test made to hold still once the user calls a change noise.

Who meets it: anyone who retakes the review screenshots with `/hand-checks`. `collect-reviews.py` writes each picture
with a changed pixel, and that person then looks at each difference. The harm is that person's time, and a real change
hidden among about 100 false ones.

### What is out of scope

- The repeated prompt has its own bug,
  [a narrowed terminal sometimes repeats its prompt](../bugs/20261230-a-narrowed-terminal-sometimes-repeats-its-prompt.md).
- The full-screen test that makes the next three tests fail has its own bug,
  [a full-screen test makes the next UI tests lose keys](../bugs/20261230-a-full-screen-test-makes-the-next-ui-tests-lose-keys.md).
- The two names of the settled decision below.

## Design Decisions (Settled)

### A proposal carries the open points, starting with the 55 unsorted differences

This proposal carries the bug's open points. Its first step sorts the 55 differences of "Everything else" by cause,
from a new pair of runs.

**Decided by:** user, 2026-12-31

### Two names are fixed apart from this proposal

Two names that vary for no reason are fixed now, outside this proposal: the notes folder in `MessageHistoryUITests`,
and the waiting tab's folder in `DirectoryWaitUITests`. This proposal does not design or check them.

**Decided by:** user, 2026-12-31

## Design Decisions (Open)

The first item is a step, not a choice. The questions after it may grow or change with its result, and none is
answered here.

Three constraints bear on several questions. They come from the bug file, and nobody has ruled on them:

- The bug file says not to skip pictures by a count of changed pixels. The cursor changed 128 pixels, and a real
  border could change as few.
- A hook that replaces an input, as `App/StalledDirectoryTestHook.swift` does, lets uniterm draw its real answer. A
  hook that replaces shown text changes the output under test.
- A change to `UnitermUITestCase` is a change to a shared UI test helper, which calls for the full UI suite. A change
  in a single test or in `UITestReviewSupport.swift` does not.

### Sorting the 55 unsorted differences

This step comes first. A new pair of full retakes in the VM, with their logs kept, puts each of the 55 pictures under
a cause.

- Every picture falls under a cause the questions below already name. The questions stand as they are.
- Some pictures show a cause not named below. Each such cause becomes a question here before any milestone is written.

The questions below depend on this result. Their list is not complete until the step is done.

### How a window ID is held still

The pane inspector's Window row shows an ID that is new on each launch.

- Fix it at its source. `WindowIDSource`, at `Packages/UnitermKit/Sources/WindowKit/WindowIDSource.swift`, line 28,
  already takes an injected `draw`, and `WindowSet` accepts a source. A Debug-only launch variable could give a fixed
  epoch from `App/`, set only for review tests. The inspector then shows the window's real ID. A relaunch under a
  fixed epoch repeats IDs, which the type's doc says does not happen.
- The test reports the ID's rectangle, and the collector leaves it out. A real change inside the rectangle is then
  hidden.
- The ID stays different, and a person looks each time.

The triage of 2026-12-31 recommends a Debug-only hook, written before the critique split this question from the next.
No answer is recorded.

### How a process ID is held still

macOS owns the process ID, so a hook could only show a false one.

- A hook shows a false PID. `UITests/MarkerUITests.swift`, line 258, asserts that the menu title holds " PID ", so a
  substituted text would partly test the hook.
- The test reports the PID's rectangle, and the collector leaves it out. That fails when the digit count changes the
  menu's width.
- The PID stays different, and a person looks each time.

No recommendation is recorded. The critique says the user decides.

### How the text cursor is held still

The terminal's cursor and an AppKit text field's insertion point are drawn by different code. No control of the blink
or the insertion point exists in the app or the UI tests, and no mechanism has been tried for either.

- Hold each steady while a review picture is taken. The mechanism for each is still to be found.
- The cursor stays as it is, and a person looks at each picture it changes.

No recommendation is recorded.

### How a map picture is known to have settled

- Take pictures until two in a row match, within a time limit. Untried. Two matching pictures show that one run
  settled, not that two runs match.
- Maps are exempt from the rule that no picture changes, and a person always looks at them. Apple can change its map
  at any time.

Both may hold together. Still open under the first: what happens when the time limit runs out.

No recommendation is recorded.

### How a test's web server port is held still

- A fixed port, with a fallback for a port already in use. The fallback brings the difference back, silently, in the
  picture the fix is for. It could fire in ordinary runs: `BrowserFixtureServer.stop()` returns "without waiting for
  the exit", so a quick next test can find the old server still listening.
- A fixed port, a `stop()` that waits for the exit, and no review picture attached when the port is still taken. The
  behavior checks stay. `collect-reviews.py` skips a check with a missing picture, so no wrong picture is kept.
- The port stays as macOS picks it, and a person looks each time.

The critique calls the second "the better shape". No answer is recorded.

### How the remaining random names are held still

Some tests add a random part to a name that a picture shows, such as `6E3E69CE.sh`. `scratch` itself stays unique in
every candidate. It isolates defaults, layout, and browser data, and a fixed path could pick up state a crashed run
left.

- Follow `scriptFile`: a unique folder with a plain visible name. Where the whole path shows, the test uses a fixed
  folder and clears it first.
- The names stay random, and a person looks each time.

Which names are left is known once the 55 are sorted. No recommendation is recorded.

### How the window behind uniterm is kept out

The VM's own Terminal showed behind uniterm in one picture. Why Terminal is open is not known.
`scripts/ui-test-vm-provision.sh`, lines 46-49, already tries to stop it reopening at login. Finding that cause comes
first.

- Remove the cause, once it is found, so no other app is open in the VM.
- Hide the VM's other apps from the guest script. It acts once, before all the tests, and nothing shows that an app
  stays hidden for the whole run.
- Hide the other apps before each review picture. A test must not hide apps on a Mac that runs UI tests directly.

No recommendation is recorded.

## Risks

- **A hook for review pictures changes what the pictures test** — likelihood: medium, impact: medium. A false value
  drawn by a hook is not what a user sees. Mitigation: the ID questions name which candidates replace an input and
  which replace shown text, and a hook is Debug-only and set only by review tests.
- **A real change is hidden** — likelihood: medium, impact: medium. A rectangle the collector leaves out, or a picture
  that is not attached, hides a change there. Mitigation: each candidate that hides part of a picture says so, and no
  picture is skipped by a count of changed pixels.
- **The list of causes stays incomplete** — likelihood: medium, impact: low. A cause outside the sample keeps some
  pictures changing. Mitigation: sorting the 55 comes first, and the final check is two full retakes with no
  difference outside what the answers leave to differ.
- **A fixed port or folder collides with a run that crashed** — likelihood: low, impact: low. Mitigation: `scratch`
  stays unique, a fixed folder is cleared first, and a taken port attaches no picture.
- **Apple changes its map** — likelihood: high, impact: low. Accepted: no test can hold that still, so a person looks
  at map pictures.

## Milestones

None yet. Sorting the 55 and every open question change what is built, so milestones are written once they settle.

Whatever the answers:

- The check of the finished work is two full retakes of the review tests in the VM, about 20 minutes of test time
  each, with no difference outside what the answers leave to differ.
- A new file under `App/`, such as a Debug-only hook, needs an entry in `scripts/ui-test-map.txt`.
- The classes that take the changed review pictures run through `make test-app-select`.

## Decision Log

- 2026-12-31: a proposal carries the open points of the review screenshots bug, starting with sorting the 55
  differences from a new pair of runs. The notes folder in `MessageHistoryUITests` and the waiting tab's folder in
  `DirectoryWaitUITests` are fixed now, apart from the proposal.

## References

- [Review screenshots change between two runs of the same uniterm](../bugs/20261230-review-screenshots-change-between-identical-runs.md)
- [Can review screenshots be retaken and compared automatically?](../reports/20261230-review-screenshots-in-the-ui-test-vm.md)
- [A narrowed terminal sometimes repeats its prompt](../bugs/20261230-a-narrowed-terminal-sometimes-repeats-its-prompt.md)
- `.claude/skills/hand-checks/SKILL.md`, "Take the review screenshots"
