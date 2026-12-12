# Work-queue run: UTERM-073 M1-M2, Open With shows the choices it cannot read

Third row of the run that began 2026-12-11. The run state and the held row are in
[the first row's report](20261211-uterm-071-m1-m3-layout-file-keeps-what-it-cannot-read.md).

Row base: "Mark the HSTS store's kept entries work implemented".

## Plan for the row

- **M1**: a value of any kind stored for a file's exact type counts as a stored choice. The chooser offers Clear Saved
  Choice for it, and says in one line when this build will not use the stored choice.
- **M2**: a save never replaces a whole stored value that is not a dictionary. The chooser turns off "Always use this"
  and says so.

Check scope: `make fmt`, `make lint`, `make check`, and the full `make test-package` for each milestone. UI class:
`FileOpenUITests`. The full package suite takes about 17 minutes on this machine.

## M1: the chooser shows a choice it cannot read

Commit: "Show a saved Open With choice this build will not use, and offer to clear it".

A value of any kind stored for a file's exact type now counts as a stored choice, so the chooser offers Clear Saved
Choice for it. When this build will not use the stored choice, the chooser says so in one line, in the alert's
informative text. That covers a value it cannot read, an applet it lacks, and an applet that no longer declares the
type. Routing still receives only the choices this build reads.

The line: "A choice is saved for this file type. This version of uniterm does not use it. It is kept as it is until
you change it. Clearing it or saving a new choice removes it for every version of uniterm." For a dynamic type, where
no choice can be saved, the last sentence is "Clearing it removes it for every version of uniterm."

### Checks

- `make fmt`, `make lint`, `make check`, `xcodebuild build-for-testing`: pass.
- `caffeinate -dimsu make test-package`, the full suite: pass, 7,038 tests, 16.7 minutes. It ran before a
  comment-only fix round. After that round `make fmt`, `make lint`, and `OpenWithTests` passed.
- **Not run: `FileOpenUITests`.** The daemon guard exited 3, naming the same ten apps as in the first row's report.
  The two new tests, `testOpenWithShowsAStoredChoiceItCannotReadLight` and `…Dark`, have never run, and nobody has
  seen the line in the alert.

Scope: the plan's list. It widened by one file, `App/AppDelegate.swift`, for the seed below. That hunk reaches only a
debug launch that sets the new variable, so no further UI class was added.

### Best guesses

Each is in the proposal's Decision Log, dated 2026-12-11.

- The wording above. It says "this file type", since the checkbox already names the type.
- The line sits in the alert's informative text, which wraps to the alert's width. The accessory stack has a fixed
  frame and would clip it. If the captures read badly, the fallback is a wrapping label in the stack.
- The UI test needs a stored value that is not a string, and the existing seed takes strings only. So the app gained
  a debug-only seed, `UNITERM_DEFAULTS_SEED_PLIST`, an inline property list written into the isolated test defaults.
  If the hook is not wanted, the UI tests and that hunk come out together.

### Review

- No correctness, plan, or proposal finding. Each of the nine checks maps to a test. Four held before this change and
  are now pinned: the extension-only match, per-entry reading, the dynamic type's refusal to save, and a save keeping
  the other entries.
- Traced by the reviewer: the chooser's "used" matches exactly when routing follows a saved choice. The seed is
  inside `#if DEBUG`, writes only when the test defaults path is set, and reads no file.
- Fixed: four comments, and the proposal's `Updated` date.
- ADR check: no conflict. The one deviation, clearing an entry this build cannot read against ADR-18's Consequences,
  was already listed in the proposal. No candidate.
- Reviewer notes, not acted on: the "every other entry as stored" tests compare values in process, so they cannot
  tell `true` from `1`. Two older tests overlap the new ones in part.

### For the user, not acted on

`.cg.yaml` has an uncommitted change this run did not make: two `restrict` rules against calling the `cg` and `rt cg`
binaries. The run's commits leave it out.

## M2: a save never replaces a whole value it cannot read

Commit: "Leave an Open With value this build cannot read in place, and say no choice can be saved".

When the whole value under the `openWithChoices` key is not a dictionary, a save writes nothing and says that it wrote
nothing. The store checks at save time, so a value that became unreadable after the chooser opened is covered. The
chooser turns "Always use this" off and disables it, shows no Clear button and no per-type line, and shows the
whole-value line. The store's doc comment states the writers' rule: the key holds a dictionary, and a new shape takes
a new key.

The line: "This version of uniterm cannot read what is stored for saved Open With choices. It is kept as it is. No
choice can be saved while it is there."

### Checks

- `make fmt`, `make lint`, `make check`, `xcodebuild build-for-testing`: pass.
- `caffeinate -dimsu make test-package`, the full suite: pass, 7,042 tests, 16.7 minutes. It ran before a
  comment-only fix round. After that round `make fmt`, `make lint`, and `OpenWithTests` passed.
- **Not run: `FileOpenUITests`.** The daemon guard exited 3 again. Four Open With UI tests have never run: M1's two
  and M2's `testOpenWithCannotSaveWhileTheSavedChoicesCannotBeReadLight` and `…Dark`.

Scope: the plan's list. `FileOpenCommandsTests` joined, since its test presenters follow the changed outcome.

### Best guesses

Each is in the proposal's Decision Log, dated 2026-12-11.

- The line does not name removing the key outside uniterm. That would hand the user a destructive command for a value
  no uniterm build wrote, and the proposal's "Leaves undone" already records that way out. This answers M2's fifth
  check.
- The wording above. It says "what is stored", since the value may not be choices at all.
- When a requested save wrote nothing, the opener posts one warning in the status area: "Your choice for <type> files
  was not saved. This version of uniterm cannot read what is stored for saved Open With choices." It appears only
  when the value became unreadable after the chooser opened. The opener said nothing about saves before. If the
  notice is not wanted, it comes out, and the outcome alone keeps a failed save from reading as saved.
- `confirm()` returns the outcome, with whether the save was not requested, saved, or wrote nothing. Every presenter
  has to say what happened to the save.

### Review

- No blocking finding. The reviewer traced every way the save flag is set: no path reports a save that wrote nothing
  as saved, and no read path writes. The status warning is posted once, in the opener's usual place, and the file
  still opens.
- `testASaveLeavesAWholeValueThatIsNotADictionaryExactlyAsStored` failed on the old code for all six kinds of value.
  The other new tests use the new outcome and could not compile on the old code.
- Fixed: two comments.
- ADR check: no conflict, and no deviation beyond the one the proposal lists. No candidate.
- Reviewer notes, not acted on: `save` reads the defaults twice before it writes, and one read would close an
  in-process gap that nothing real triggers. One new test's save half repeats older tests.

### Bug found, not fixed

`make test-package-select PACKAGE_TESTS='A|B'` passes the `|` to the shell unquoted, and the run exits 127 after the
build. Names separated by spaces work. It is a usage trap in the Makefile, outside this row. It is filed as
`spec/bugs/20261211-test-package-select-breaks-on-a-pipe-in-its-names.md`.

## Row review

Commit: "Assert the Open With warning's own words, and route its captures to review".

No correctness or security defect. The reviewer traced each state of the chooser against a value that changes
between the alert and the answer. Neither Clear nor a save can write over a whole value this build cannot read, and
no state has the alert say one thing while the outcome does another. The two lines and the status warning use the
same words for the same things.

- Fixed: the test of the "choice was not saved" warning built its expected text from the code under test. It now
  holds the sentence itself.
- Fixed: the four new UI tests said their captures were for a person to judge, and attached them outside the review
  helper. They use `keepForReview` now, under the checks `uterm-073-m1-unused-choice-look` and
  `uterm-073-m2-unreadable-choices-look`.
- Fixed: M1's As built line, which M2 made wrong, and a reason repeated at four comment sites.
- ADR check: no conflict. It raised the writers' rule, that the key always holds a dictionary, as a weak candidate
  for an ADR-18 amendment. It is not recorded as a candidate: it applies ADR-18's Consequences to one defaults key.
- Reviewer notes, not acted on: for a dynamic type with an unreadable whole value, the line says no choice can be
  saved while it is there, though a dynamic type never saves. A Clear pressed after the whole value turned unreadable
  writes nothing and posts no notice.

Checks: `make fmt`, `make lint`, `make check`, `xcodebuild build-for-testing`, and `OpenWithTests`,
`RoutedOpenerTests`, `FileOpenCommandsTests` pass. The fixes change one test, comments, and UI test code, so the full
package suite did not run again. UI classes: not run.

## Left to the user for this row

- Run `FileOpenUITests` once the apps the daemon guard names are reopened, and look at the four chooser captures.
