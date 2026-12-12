# Work-queue run: UTERM-071 M1-M3, the layout file keeps what it cannot read

First row of the `/work-queue next 4` run started 2026-12-11. This report carries the run state.

## Run state

Run base: the snip commit on `develop` at the start of the run, after "File a bug for a task table entry that outlives
its fiber". Every row runs serially in the main checkout. No row branches or worktrees.

| Row | Milestone | Status |
|---|---|---|
| UTERM-071 M1-M3 | M1 | DONE |
| UTERM-071 M1-M3 | M2 | DONE |
| UTERM-071 M1-M3 | M3 | DONE |
| UTERM-072 M1 | M1 | DONE |
| UTERM-073 M1-M2 | M1 | DONE |
| UTERM-073 M1-M2 | M2 | DONE |
| UTERM-074 M1-M2 | M1 | DONE |
| UTERM-074 M1-M2 | M2 | DONE |
| UTERM-062 M6 | M6 | HELD |

Held: UTERM-062 M6 is the user's own hands-on check of tabs in the four viewers. Its queue note says it advances when
the user reports the check, so the run held it and took UTERM-074 M1-M2 as the fourth row.

Another session works in this checkout on `develop` and has rewritten its own commits during planning. The run commits
by path and checks each review's base for ancestry.

Task T1, the second first-try CI measurement, runs after the last row, since `make ci-waiting-evidence` reported its
check as fired.

## Check scope

The project's CLAUDE.md "Test Scope" rule applies. Each milestone runs `make fmt`, `make lint`, `make check`, and the
full `make test-package`, plus the UI classes that test the changed behavior. Every milestone in this run changes a
persisted store, so each counts as a reach and requires tests. The local package suite took 2 to 5 minutes in cg's
history through 2026-11-28. This row's UI classes: `LayoutUITests` and `PlaceholderPaneReviewUITests` for M1;
`LayoutUITests`, `RestoredGroupAdoptionUITests`, and `ExecPaneUITests` for M2; none for M3.

## Best guesses from the plan

- The version list lives in the doc comment on `LayoutMigrations` and `LayoutCodec.currentVersion`. The pinned-members
  test's failure text points to it. No docs page covers layout versioning.
- The stand-in pane is its own applet type beside `PlaceholderApplet`, since it holds node bytes, not a description.
- M3's new copy names are `layout.kept-N.json` and `policy.kept-N.json`.

## M1: the reader keeps what it cannot read

Commit: "Keep the windows and nodes of a layout file that this build cannot read".

The reader no longer throws for one node or one window. A node it cannot read becomes a stand-in pane that holds the
node's bytes, with a fresh ID. A window with no tree or an unknown member becomes a stand-in window. Unknown top-level
members are written back. The file is version 6. The restore step has no failure path, and the copy kept aside for a
window that did not reopen is gone with its notice. `LayoutSaver.runBeforeSaves` went with it, since that path was its
only caller.

### Checks

- `make fmt`, `make lint`, `make check`: pass.
- `caffeinate -dimsu make test-package`, the full suite, after the last edit: pass, 1,006 s. Three full runs this
  milestone took 1,010, 1,002, and 1,006 s. cg's history through 2026-11-28 held 2 to 5 minutes, so the suite has grown
  about fourfold.
- `xcodebuild build-for-testing`: pass. The UI test bundle compiles.
- **Not run: `LayoutUITests` and `PlaceholderPaneReviewUITests`.** `scripts/ui-run-daemon-guard.sh` exited 3 twice. It
  named Control Center, 1Password 7, Preview, Music, Calendar, Messages, Home, Mattermost, Finder, and WezTerm as
  holding a session from an earlier `testmanagerd`. The run did not pass `UI_NEW_DAEMON_OK=1`. The new test
  `PlaceholderPaneReviewUITests/testStandInPaneAndWindowForReview` has never run, and nobody has seen the stand-in
  pane or window on screen.

Scope: the plan's list. Nothing widened. The change also touched `PaneModel` and `AppletKit`, which the full package
suite covers.

### Best guesses

Each is in the proposal's Decision Log, dated 2026-12-11.

- Focus inside kept bytes goes to the stand-in only when the reader met the focused ID before it stopped reading that
  node. It never scans kept bytes. Otherwise the window focuses its first pane, and a save writes that pane's ID. If
  wrong: a focused pane under a node that failed early loses focus at restore. Nothing is lost from the file.
- IDs inside a kept node do not count as taken for the rest of the tree. A readable node that repeats an ID met inside
  kept bytes keeps its ID, and the file keeps its duplicate. M1's repeated-ID check is amended to say so.
- The window's mark is raised to the largest ID the reader met, kept nodes included. The risk about an ID inside kept
  bytes now covers only IDs the reader never reached.
- A stand-in window opens at a default size, cascaded from the active window. Reading a frame from its bytes would
  read what it keeps unread.
- A program sees a stand-in pane as type `stand-in` with a null payload.
- `WindowSet` with no restore factory stops on a precondition. That is a wiring error, not a file fault.

### Review

- Fixed, confirmed: a stand-in could take the ID inside its own bytes when the window's mark was missing or the wrong
  type. Later splits would then write duplicate IDs. The ADR check raised the same point against ADR-02 P3.
  `testAStandInNeverTakesAnIDTheReaderMetInItsBytes` failed before the fix.
- Fixed, traced and confirmed: the UI test's stand-in window capture could shoot the main window, since the stand-in
  window opens inside the main window's frame. The test now raises it through the Window menu first. Not run.
- Fixed: a focus naming a readable split was kept. It is dropped again, and a test failed before the fix.
- Fixed: the Decision Log lacked the kept-ID guess, and the focus check overstated what a save keeps.
- Added: tests that run a program's commands on a stand-in pane beside a real placeholder, and that show a stand-in
  window is neither listed nor a target.
- Fixed: four comment findings and a stale test name.
- ADR check: no conflict. ADR-18 is `proposed`, so its notes are advisory. Advisory: the weight and frame repair is
  also an ADR-18 P4 case, and the proposal's deviation names only P2. No ADR candidate passes the bar.
- Reviewer notes, not acted on: a group whose source is a stand-in names nothing after the next launch, since the
  stand-in takes a new ID. `PaneRestoration` and `PaneTree` both replace zero or repeated IDs. `decodeNode` copies its
  ID set at each node.

### Left open

- The two UI classes, and a look at the stand-in captures.
- Whether Cmd-backtick reaches a covered stand-in window. The Window menu lists it by title, "Unread window".

### For the user, not acted on

`proposals.py freeze` reports edits this run did not make, all with origin `other`: UTERM-003 (lines 269-270 and a
2026-12-07 log entry), UTERM-017 (line 59 and a 2026-12-06 entry), and UTERM-042 (line 228 and a 2026-12-06 entry).

## M2: a control and a group record are kept as written

Commit: "Write a pane's control and a group's record back as the layout file had them".

A pane's control, with its exec declaration, and a group's controller record are each held as the exact bytes the file
had. A save writes them back until the control or the record changes in this build. A control with an unknown mode,
driver, or member is unread as a whole: the pane runs disconnected, declares nothing, and its badge says it holds
control this build cannot read. Held bytes travel with a pane through a move and a close and reopen, and stay inert.

### Checks

- `make fmt`, `make lint`, `make check`: pass.
- `caffeinate -dimsu make test-package`, the full suite, after the last edit: pass, 1,009 s.
- `xcodebuild build-for-testing`: pass after the first round. The UI test file did not change in the fix round.
- **Not run: `LayoutUITests`, `PlaceholderPaneReviewUITests`, `RestoredGroupAdoptionUITests`, `ExecPaneUITests`.** The
  daemon guard exited 3 again, with the same ten apps. The new test
  `PlaceholderPaneReviewUITests/testUnreadControlMarkerForReview` has never run, and nobody has seen the badge or its
  menu on screen.

Scope: the plan's list, plus `PlaceholderPaneReviewUITests` for the new test. Nothing else widened.

### A contract that changed

A declaration with a member this build does not know used to be declared without that member, and the next save left
the member out. A hand-added `"environment":{"TOKEN":"secret"}` was scrubbed that way. Now the whole control is unread.
Nothing is declared, and the bytes are written back as the file had them, the value included. This follows the settled
decision "A part this build does not hold" and the accepted risk "Keeping bytes holds paths and bookmarks". The ADR
check found it consistent with ADR-03 and ADR-18 P3 and P4, since nothing unread is acted on.

### Best guesses

Each is in the proposal's Decision Log, dated 2026-12-11.

- Run and a driver's end keep the held bytes, since neither is in the save. If wrong, `set(driver:)` drops them.
- An adoption the user allows keeps a held record, since the record already names the adopter. Give Group drops it.
- A control with driver `exec` and no declaration this build can read is unread. Its saved mode no longer shows.
- A move or a reopen carries what a save would write. A mode the user enabled shows at the destination as saved
  intent, and is not live.

### Review

- Fixed, confirmed: a record the selector refuses counted as read, and the Pane Inspector printed its strings. The
  proposal says such a record is kept as bytes. It is now held unread. A test failed before the fix.
- Fixed: two test helpers skipped where they should fail.
- Added: a test that pins the order on a move, declare first and carry second. Swapping the order made it fail.
- Removed: the reader's interpreter-path check, which the members table made unreachable. A test still pins that an
  interpreter path makes the control unread.
- Fixed: comments that overpromised about environment values, a comment naming the wrong cause, and doc layout.
- ADR check: no conflict, no deviation, no candidate.
- Reviewer notes, not acted on: the guard that drops held bytes on a declaration given in this build has no live
  caller on a pane with held bytes. `LayoutGroupCodecTests.record(of:)`, older code, still skips where it could fail.

### Left open

- The four UI classes, and a look at the badge captures.

## M3: kept-aside copies stay

Commit: "Never delete a kept-aside copy of the layout file or the policy file".

Both stores lost their limit of five kept-aside copies. A new copy is named `layout.kept-N.json` or
`policy.kept-N.json`, which an older build's prune does not count. Copies still under the old name are renamed without
replacing any copy. The layout store renames at the start of the launch read, under the layout lock. The trust store
renames on every locked load, since it has no launch step and an older build can run beside it. One shared type,
`KeptCopies` in `AtomicFile`, does the numbering and the move for both stores.

### Checks

- `make fmt`, `make lint`, `make check`: pass.
- `caffeinate -dimsu make test-package`, the full suite, after the last edit: pass, 1,006 s.
- `xcodebuild build-for-testing`: pass. `UITests/LayoutUITests.swift` changed only its file-name filters.
- No UI class was in scope. `LayoutUITests` now looks for `layout.kept-` and has not run since.

Scope: the plan's list. The change added `AtomicFile`, which the full package suite covers.

### Best guesses

Each is in the proposal's Decision Log, dated 2026-12-11.

- The trust store renames on every read and change, under its lock. The decision "Kept-aside copies take a name older
  builds do not count" said "at launch", and is amended in place. If wrong: one folder listing per locked load is
  spent for nothing.
- Every new or renamed copy takes a number above every copy under either name.
- A rename that fails is left and tried again later. It never stops a launch or a read.
- The move is an exclusive rename, so a name that is taken is never replaced. On a file system without that call it
  looks first and then renames, which is safe only under the store's lock. No test reaches that fallback.

### Review

- Fixed: a test's doc claimed it catches a rename outside the store's lock. It does not, and no test can without a
  timed wait. The doc now says what the test proves, and the As built block names the gap.
- Fixed: `KeptCopies.renameExclusive` was public only for a test. It is internal now.
- Fixed: two comments that still said "at launch" and "it moved nothing".
- Traced clean by the reviewer: the test stand-ins match the old prune exactly, against the code before this row. The
  fallback's lock assumption holds for every caller. The launch marker rules are unchanged.
- Also fixed by the milestone: the trust store's keep move was a plain rename, which could replace a name that
  appeared after its listing.
- ADR check: no conflict. It raised "kept copies are never deleted and take a new name" as a weak candidate. It does
  not pass the bar: it applies ADR-18 P2 to two stores, and the proposal's review already ruled that no decision here
  earns an ADR.

### Left open

- The `ENOTSUP` fallback has no test.

## Row review

Commit: "Pin two layout reader rules with tests and name every repair the reader makes".

Range: the three milestone commits above the run base. No correctness or security defect. The reviewer traced how the
milestones meet: a control on a node that became a stand-in is written once, inside the kept bytes. A stand-in's
fresh ID never reaches a saved member list. A closed stand-in reopens from its own bytes. No leftover reference to
the removed copy-aside path or the old copy names remains outside the old-form prefix, the tests, and old proposals.
Every member name, driver kind, and access mode any earlier writer wrote is in today's tables, so an older file
cannot open as stand-ins.

- Added: a test for a repeated ID whose earlier holder sits inside kept bytes. Counting kept IDs as taken made it
  fail.
- Added: a test that a focus the reader never met falls to the first pane, and that a save writes that pane's ID.
- Added: an assertion that a stand-in window's style is exactly titled and closable.
- Amended: the ADR-18 P2 deviation now names P4 too, and lists every repair the reader makes. Beyond the weight, the
  frame, and the screen, those are a focus left out, a mark repaired or raised, a member dropped from a group with no
  stand-in, a repeated member kept once, and a repeated unknown top-level key keeping its last value.
- Added: two ADR Deviations entries, both against the `proposed` ADR-18. Closing a stand-in pane or window discards an
  entry this build cannot read, against the ADR's Consequences. A node or window kept whole for an unknown member
  costs the readable panes inside it, which follows P4 over P1.
- Amended: the M1 check on a known member with an unreadable value, which M2's held control and record overtook.
- Fixed: the proposal's `Updated` date, a comment wrong for the trust store, one rule restated at four sites.

Checks: `make fmt`, `make lint`, `make check` pass. The full `make test-package` ran 6,972 tests with no failure.
UI classes: not run, as for each milestone.

ADR candidates raised by the ADR check, recorded here and not written: "kept-aside copies are never deleted, in any
store" and "closing an unread entry discards it". Both would be amendments to ADR-18, which only the user changes.
Neither passes the bar for a new ADR: each applies or departs from ADR-18 for this proposal, and the departure is
now listed under ADR Deviations.

## Left to the user for this row

- Run `LayoutUITests`, `PlaceholderPaneReviewUITests`, `RestoredGroupAdoptionUITests`, and `ExecPaneUITests`, once the
  apps the daemon guard names are reopened. Look at the captures of the stand-in pane, the stand-in window, and the
  unread-control badge. No package test asserts the stand-in's wording.

## Final review of the run

Range: the run base to "Mark the terminal engine's environment work implemented", 19 commits. No ADR file was added
or edited in the range, so the ADR review had nothing to read. The rows' reports are:

- [UTERM-072](20261211-uterm-072-m1-hsts-store-keeps-entries.md)
- [UTERM-073](20261211-uterm-073-m1-m2-open-with-unread-choices.md)
- [UTERM-074](20261211-uterm-074-m1-m2-engine-leaves-environment-alone.md)
- [The second first-try CI measurement](20261212-ci-first-try-second-measurement.md)

The code of the four rows composes. `KeptCopies` names each store's copies by its own base in its own folder, so the
HSTS clear cannot reach a layout or policy copy. The move of the scanner and the lock helper lost nothing. The three
rows that edit `App/Main.swift` and `App/AppDelegate.swift` compose, and the debug seed still reaches the defaults.
No test in the range touches the real home folder, defaults, keychain, clipboard, or network. No commit holds the
`.cg.yaml` edit, a screenshot, or a build artifact.

Findings and what became of them:

- Fixed: UTERM-072's code followed the run's own pending override, not the user's decision that a newer file is left
  untouched. The code now honors the decision, and the override is withdrawn. See the UTERM-072 report's "Final
  review".
- Fixed: UTERM-071 and UTERM-072 filed the same newer-version case differently against ADR-18. Both now say "no
  carve-out".
- Fixed: a `KeptCopies` comment, the badge and inspector wording, and a sentence written in two places.
- For the user: UTERM-074 has a Decision Log entry tagged override pending for M1's interim engine change. The run
  closed it as moot in a later entry, since M2 replaced that change in the same row. The user answers a pending
  override, not the run.
- For the user: `CLAUDE.md` still says "a second first-try measurement" and names
  `spec/reports/20261205-ci-first-try-failures.md`. The script now counts toward the next measurement and names the
  new report.
- For the user: UTERM-067's Stores table and As built still say kept copies stop at five. UTERM-071 lifted that.
- Note: the new user-visible strings say "kept" four ways: "as they were", "as it is", "as it was", "as written".

Checks on the final tree: `make fmt`, `make lint`, `make check`, `xcodebuild build-for-testing`, and the full
`make test-package` pass, 7,076 tests. A full run on the tree before the final fixes also passed.

### UI classes not run in this run

`scripts/ui-run-daemon-guard.sh` exited 3 on every attempt, from the first milestone to the last. It named Control
Center, 1Password 7, Preview, Music, Calendar, Messages, Home, Mattermost, Finder, and WezTerm. The run never passed
`UI_NEW_DAEMON_OK=1`. No UI run started, so no crash report check applied. Not run:

- UTERM-071: `LayoutUITests`, `PlaceholderPaneReviewUITests`, `RestoredGroupAdoptionUITests`, `ExecPaneUITests`
- UTERM-072: `BrowserUITests`
- UTERM-073: `FileOpenUITests`
- UTERM-074: `TerminalUITests`, `MapViewerUITests`, `TabsUITests`, `ReplUITests`

Eight new UI tests have never run. Nobody has seen the stand-in pane, the stand-in window, the unread-control badge,
or the two Open With lines on screen. UTERM-074 changes the app's launch path, and only a UI run exercises its real
start order.

### Pending overrides waiting on the user

- UTERM-072, "How builds without this reader share the file": an older build leaves a version 2 file with a short
  `\u` escape untouched, where the text says it overwrites it.
- UTERM-074, "How the engine shapes the environment its children see": the patch is the eighth, where the text says
  seventh.

### ADR candidates

None recorded. The ADR checks raised three possible amendments to ADR-18, which is still `proposed`, and none passes
the bar for a new ADR: the app never edits its process environment, a user can close or clear a stand-in for data
this build cannot read, and kept-aside copies are never deleted. The first was ruled out in UTERM-074's own review.

### Edits the run found and did not make

- `proposals.py freeze` reports hunks of origin `other` in UTERM-003, UTERM-017, and UTERM-042.
- `.cg.yaml` holds an uncommitted change with two `restrict` rules.

### Bugs filed

- `20261211-test-package-select-breaks-on-a-pipe-in-its-names`
- `20261211-a-failed-async-terminal-test-ends-the-whole-test-run`
- `20261211-a-failed-move-aside-past-the-read-bound-loses-a-carried-host`

## After the run

The user answered the two pending overrides, and asked for the leftover edits to be made without further questions.

- UTERM-072: the bullet and the risk now say an older build leaves a version 2 file with a short `\u` escape
  untouched. A correction of fact, with the old text quoted in the Decision Log.
- UTERM-074: the decision now says the patch is the eighth. A correction of fact.
- UTERM-067 carries a "Superseded in part by UTERM-071" marker where it says kept copies stop at five.
- `CLAUDE.md` now says the waiting check counts toward the next first-try measurement, and points to the report the
  command names.
- `.cg.yaml` is committed with its two `restrict` rules.

No pending override from this run remains. The UI classes are still not run.
