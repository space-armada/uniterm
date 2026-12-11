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

In progress.
