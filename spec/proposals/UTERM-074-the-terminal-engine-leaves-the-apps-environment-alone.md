# UTERM-074: The Terminal Engine Leaves the App's Environment Alone

**Status:** implemented
**Created:** 2026-11-27
**Updated:** 2026-12-12

## Dependencies

- UTERM-023, which made the `uniterm` command drop loader variables. That scrub runs in the command's own process, and
  this proposal leaves it alone
- UTERM-046, whose M3 added the terminal integration test that the sibling bug ends

## Impacts

None.

## ADR Deviations

None.

## Summary

Starting the terminal engine no longer edits the environment of the whole process. The engine hands each child shell the
environment it should see.

## Motivation

Two bugs share one cause.

The engine edits process-wide state to shape what its children see. `GhosttyTerminalEngine.init` calls
`setenv("GHOSTTY_RESOURCES_DIR", ...)`. `InheritedEnvironment.scrubProcess()` calls `unsetenv` on every inherited
variable the app wants to keep out of shells. Anything else in the process that reads the environment afterwards sees the
edited one. `setenv` and `unsetenv` are also unsafe while another thread calls `getenv`.

In the app this is one engine for the life of the process, so the effect is small. In the package test process it leaks
from one test class to the next.

- The bug "The terminal engine changes the app's own environment" saw `TerminalSessionIntegrationTests` fail after a new
  test started a real engine. One test reported the local hostname. One ended the process with no result.
- The bug "A terminal test ends the test process with no result under `make test-package-select`" traced the silent exit
  to the scrub. The process ends whenever its environment holds a variable that `scrubProcess()` unsets. A clean
  environment passes.

A test that starts a real engine restores the environment by hand today. That is a workaround, and the next such test
must remember it.

The startup scrub has a stated reason. A launch's `environment` can add or replace a variable but never remove one, so
unsetting at startup is the only way to keep a variable out of every shell. Any fix has to keep that guarantee.

## Design Decisions (Settled)

### How the engine shapes the environment its children see

uniterm stops editing the process environment, and carries an eighth libghostty patch to do it. The engine hands each
shell a filtered base environment. libghostty starts once in `main`, takes the resources directory and the scrub list
there, and copies the environment it reads. uniterm calls no `setenv` or `unsetenv`.

The user also kept the check script against `setenv` calls, as its own question.

**Decided by:** user, 2026-12-08

### How the patch and the engine divide the work

Four parts carry out the decision above.

- **The engine gives each child its base environment.** The engine is given a base. The app gives a snapshot of its
  own process environment, read from libc's `environ` right after libghostty's start, with each value's exact bytes.
  `PATH` is the exception: the engine reads it as text and sets it per surface, so its bytes that are not valid UTF-8
  become U+FFFD. One public start entry starts libghostty and takes that snapshot. A later call returns the first
  result, and a call with other options fails. A test gives a base it builds. The engine filters the base by the scrub
  list. A patched surface option hands the filtered base to libghostty, which uses it where it would have read its own
  copy of the process. Everything libghostty does to a base still happens: its own removals, its `TERM` and `PATH`
  handling, and shell integration. uniterm's own variables and the launch's stay per-surface `env_vars`, as today.
  libghostty applies those last, so uniterm's `GHOSTTY_BIN_DIR` and `PATH` still win over the values libghostty sets.
- **libghostty starts once, at the start of `main`, with the resources directory as an input.** The patch lets that
  one-time start take the resources directory, and the given value wins over an inherited `GHOSTTY_RESOURCES_DIR`. The
  directory stops being a parameter of each engine, since libghostty caches it once for the process. libghostty's own
  `LANG` and `LANGUAGE` edits then happen before AppKit starts a thread. The app takes its base snapshot after that
  start, so shells keep the `LANG` libghostty chose.
- **libghostty copies the environment at start.** Today it keeps a slice of libc's `environ` array, with the length
  counted at start. It reads that slice at every config load and every new surface. The patch makes it copy the
  environment into memory it owns. A later edit by a test or a library can then leave libghostty's view stale, but
  never unsafe. The patched start also takes the scrub list, as names and prefixes, and reads none of those variables.
  Today the startup scrub runs before libghostty starts, so libghostty never sees an inherited `GHOSTTY_LOG` or
  `GHOSTTY_MAC_LAUNCH_SOURCE`. That stays true. The list still lives in one place, in Swift.
- **uniterm calls no `setenv` or `unsetenv`.** `main` reads the `UNITERM_` debug variables without removing them.
  `scrubProcess` goes away. The scrub list stays, as the filter over the base. A check script fails the build when app
  or package source calls `setenv`, `unsetenv`, or `putenv`. The `uniterm` command's loader scrub is one exception,
  since it runs in its own process. M1's regression probe is the other, since it runs in a probe process of its own.

The review read the pinned libghostty source for this. These facts decided it:

- libghostty has no per-child environment option. A surface's `env_vars` add or replace a variable, and are applied
  last. They cannot remove one. A config line `env = KEY=` only drops `KEY` from that override list.
- The cause of the test crash is traced to source, and a probe confirmed it on the build without the new patch.
  `ghostty_init` slices `environ` and
  never re-reads it on macOS. An `unsetenv` of a variable present at launch shifts the array, so the slice ends in a
  null entry. The 2026-12-04 probe in the bug file agrees: scrubbing before the first engine made the test pass.
- The edits reach further than the two the Motivation names. Three test classes set `SHELL`, `ZDOTDIR`, and
  `SSH_AUTH_SOCK` in the process after libghostty has started, and unset `SSH_ASKPASS`. `ghostty_init` itself sets
  `LANG`.
- One more bug has the same cause. The app reads `UNITERM_PLACE_NAMES` from the process after `main` has unset it. So
  the UI tests' "place names off" setting never applies. With no unset, the read works. The debug overrides that name
  another build of the image and document helpers are read the same way, so they start working in debug builds too.
- The "reported the local hostname" failure is not explained by this trace. Nothing here claims to fix it.

Options not taken:

- A one-time process setup before libghostty starts, with a guard against a late call. It needs no patch. It keeps the
  process edit, leaves the `UNITERM_PLACE_NAMES` read broken, makes `ZDOTDIR` one per test process, and lets the scrub
  test prove something only when the launch environment happens to hold a scrubbed variable.
- A child process for each test that starts an engine. The scrub test would still crash, since its own `setUp` starts
  an engine before the scrub runs.
- A smaller patch that only removes variables per surface. Tests would still edit the process for `ZDOTDIR`.
- The same patch without the copy at start. Any later edit by a test or a library would bring the crash back.
- Dropping the startup scrub. Shells would inherit `MAKEFLAGS`, `TMUX`, and the rest again, which the scrub shipped to
  stop.
- Today's hand restore. The user ruled out a test-side fix on 2026-12-05.

The patch is the eighth that uniterm carries. Each one is reapplied when the libghostty pin moves.

Amended 2026-12-11; see Decision Log.

**Decided by:** proposal-reviewer (autonomous), 2026-12-08

### Who picks the shell a new terminal runs

uniterm picks the shell for new tabs and restored tabs alike, with one function that copies libghostty's rule. No shell
changes for a new tab. The pick is explicit, and the two cannot disagree.

Options not taken:

- libghostty picks the shell for the app, and uniterm passes no command for a plain shell. The user chose this on
  2026-12-08, and changed it on 2026-12-10. The pick is a hidden flow: it depends on `SHELL`, `TERM_PROGRAM`, and how
  uniterm was started. A uniterm started from a terminal could run `SHELL` in a new tab and the login shell in a
  restored one.
- uniterm always picks the shell by one rule, the passwd entry first, for new shells and replay alike. It changes which
  shell a uniterm started from a terminal runs, from `SHELL` to the passwd shell.
- Replay alone switches to libghostty's rule, and new tabs keep libghostty's own pick.
- No change. The zsh tests then run whatever shell the developer has, and replay keeps its own pick.
- A patch that reads `SHELL` from the handed-over environment. libghostty's gate on `TERM_PROGRAM` would still ignore
  it in a test process, so the patch would have to grow.

Amended 2026-12-11; see Decision Log.

**Decided by:** user, 2026-12-10

### How a given shell reaches libghostty

The one function is `ShellPick`. It reads the engine's filtered base, not the process. The engine takes an optional
shell, which replaces `ShellPick`'s result. The tests give zsh, so a test's shell never depends on the developer's own.
The app gives none.

The given shell, or `ShellPick`'s result when none is given, is each shell surface's own command, for a new shell and
for a replay alike. The generated config names no command. libghostty runs a surface's command the way it runs its own
pick, with the same login wrapping and the same shell integration. The engine keeps the value, so a session made after
a palette change rebuilt the config still runs it.

Amended 2026-12-11; see Decision Log.

**Decided by:** proposal-reviewer (autonomous), 2026-12-08

## Design Decisions (Open)

None.

## Risks

- **A libghostty pin move breaks the patch** — likelihood: medium, impact: medium. The patch touches libghostty's
  start, its environment handling, and its surface options. Mitigation: the build stops when a patch does not apply,
  and M1's checks fail when the patched behavior is lost.
- **A variable the scrub keeps out of shells reaches one** — likelihood: low, impact: medium. Mitigation: the scrub
  list's own tests stay, and M2 checks that a shell sees none of the scrubbed variables when its base holds them.
- **A shell loses a variable libghostty used to settle for it** — likelihood: low, impact: medium. libghostty chooses
  a `LANG` at start, and removes loader and launch variables from each child's base. Mitigation: the patch swaps the
  base inside libghostty's own function, so its removals still run. The app takes its snapshot after the start. M1
  and M2 check them.
- **The "reported the local hostname" failure has another cause** — likelihood: low, impact: medium. The trace does
  not explain it. Mitigation: its bug file stays open until full package runs show it gone, and M2 records those runs.
- **`ShellPick` drifts from libghostty's rule when the pin moves** — likelihood: low, impact: low. `ShellPick` copies
  libghostty's rule from the pinned source, and libghostty no longer picks for a shell tab, so no test would show a
  drift. Mitigation: `ShellPick`'s doc comment names the libghostty functions it copies, to reread at each pin move.

## Milestones

### M1: libghostty takes a child's base environment and owns its copy

**Status:** DONE

The eighth patch, with the checks that prove it. Until M2, the engine also hands each new child a snapshot of the
process environment, taken as its session starts, so the existing tests keep passing. Amended 2026-12-11; see Decision
Log.

- A surface given a base environment starts its child from that base, not from libghostty's copy of the process.
- libghostty's own removals still apply to a handed-over base. The base holds libghostty's Xcode marker and the loader
  variables it removes with it, none of which is on the scrub list. A shell sees none of them.
- A regression test removes a variable that was present at launch, after an engine has started. A second engine and a
  new shell then start without a crash.
- libghostty's start takes the resources directory, and uses it over an inherited `GHOSTTY_RESOURCES_DIR`.
- libghostty's start ignores an inherited `GHOSTTY_LOG`, `GHOSTTY_MAC_LAUNCH_SOURCE`, and `GHOSTTY_RESOURCES_DIR`. The
  check runs in a process of its own, since libghostty starts once per process. It starts that process with
  `GHOSTTY_MAC_LAUNCH_SOURCE=app` and creates a surface after the start. libghostty still treats the process as not
  started from the desktop, and its own copy still holds `LANG`.
- The As built block lists each variable libghostty still reads from its own copy and not from the base, such as the
  `HOME` its bash integration uses.

**As built:**

- The patch is `008-child-base-environment.patch`. The start is a new `ghostty_init_with_options`, which takes the
  resources directory and the scrub list. `ghostty_init` stays, as the same start with no options. Both copy the
  environment. A surface takes its base through three new trailing fields, with a flag that says a base is given, so an
  empty base is a valid one. See the Decision Log for the choices.
- The regression test failed on the build without the patch. The probe died while the second engine loaded its config,
  right after the `unsetenv`. It exited with status 1, and libghostty's own crash handler wrote a report under
  `~/.local/state/ghostty/crash/`. That confirmed the traced cause, and the settled decision now says so.
- The checks that need libghostty's start run in an `xctest` process of their own. The test re-runs one probe of its
  own test bundle with an environment it sets, so no Makefile pass is needed, and a crash ends only the probe. The five
  probe processes take about 2 seconds together. Each probe keeps libghostty's crash reporter files in its own
  folder, never the user's.
- macOS drops every `DYLD_` variable as a child passes through the setuid `login`, so a shell never sees them either
  way. The test checks that too. The removals check proves itself on `__XCODE_BUILT_PRODUCTS_DIR_PATHS`,
  `__XPC_DYLD_LIBRARY_PATH`, `LD_LIBRARY_PATH`, `SECURITYSESSIONID`, `XPC_SERVICE_NAME`, and
  `GHOSTTY_MAC_LAUNCH_SOURCE`. A base without the Xcode marker shows the other four reach a shell. With that base the
  shell saw `XPC_SERVICE_NAME=0`, not the base's value, so the check reads only its presence.
- When the process starts with no `LANG`, libghostty sets both `LANG` and `LANGUAGE` in the process from the system's
  locale. So the "not started from the desktop" check puts its `LANGUAGE` in a base.
- Until M2, the engine starts each child from a snapshot of the process environment taken as the session starts. See
  the Decision Log. With it, `testShellSeesTheScrubbedEnvironmentAndUnitermsIdentity` already passes under
  `make test-package-select` with `MAKEFLAGS` set. M2's check for it still stands.
- The `LANG` check needs a system locale with both a language and a region.
- libghostty still reads these from its own copy, not from a base, on the macOS embedded path. Its command-line
  actions also read `VISUAL`, `EDITOR`, and others, but uniterm never runs them:
  - At its start: `GHOSTTY_LOG`, `TMPDIR` and `TMP`, `GHOSTTY_RESOURCES_DIR` when no directory is given, and the crash
    reporter's `XDG_STATE_HOME`, `XDG_CACHE_HOME`, and `HOME`. The locale step reads `LANG` from the process itself,
    before the copy, and may set `LANG` and `LANGUAGE` there.
  - At each config load: `GHOSTTY_MAC_LAUNCH_SOURCE` and `TERM_PROGRAM`, which decide whether the process came from a
    terminal, `SHELL` when it did and no command is set, and `HOME` and `XDG_CONFIG_HOME` for `~/` paths and theme
    folders.
  - At each new surface: `GHOSTTY_MAC_LAUNCH_SOURCE`, which decides whether `LANGUAGE` is removed from the base, and the
    `HOME` the bash integration uses for `HISTFILE` when the base has none.
  - In the child after the fork: `PATH`, to find a command named without a slash. libghostty always runs
    `/usr/bin/login`, so this goes unused today.
  - In Zig's I/O layer: `PATH`, `TERM`, `NO_COLOR`, `CLICOLOR_FORCE`, and `ZIG_PROGRESS`. A process libghostty spawns
    through it, such as the opener of a clicked link, gets libghostty's copy as its environment.
- Two C libraries libghostty links read the process environment with `getenv`, not the copy. So the scrub list cannot
  keep a variable from them:
  - The crash reporter reads `SENTRY_DSN`, `SENTRY_DEBUG`, `SENTRY_RELEASE`, and `SENTRY_ENVIRONMENT`, on the thread
    libghostty's start spawns. uniterm reaches this at every start.
  - gettext reads `LANGUAGE` and `OUTPUT_CHARSET` on each translation. It is reached through `ghostty_translate` and
    the command palette's entries, which uniterm does not call today.
- When a surface's base runs out of memory, the result depends on the step:
  - Copying the base into the surface fails the surface. `ghostty_surface_new` returns null, and the Swift side throws
    `surfaceCreateFailed`.
  - Cloning that copy for the child falls back to libghostty's own copy, as it already did when reading its
    environment failed. The patch leaves that path alone.
- The interim snapshot reads the process through Foundation, which holds values as strings. A probe found that a value
  that is not valid UTF-8 still arrives, but each bad byte becomes U+FFFD. libghostty's own copy keeps the exact bytes.
  M2's snapshot inherits the same difference if it reads through Foundation. It does not: M2 reads libc's `environ`,
  so it keeps the exact bytes. See M2's As built.

### M2: The engine leaves the process environment alone

**Status:** DONE

Amended 2026-12-11; see Decision Log.

- Starting a real engine in a test leaves the process environment as it found it.
- A shell started by the engine sees none of the scrubbed variables, even when its base holds them.
- `TerminalSessionIntegrationTests/testShellSeesTheScrubbedEnvironmentAndUnitermsIdentity` passes under
  `make test-package-select` with a scrubbed variable in the environment.
- The hand-written environment restore in the tests that start a real engine is gone. Those tests no longer set or
  unset a variable in the process. The one exception is M1's regression test.
- A shell of a uniterm started with no `LANG` sees the `LANG` libghostty chose. The check states the `LANG` its own
  process needs.
- uniterm's `GHOSTTY_BIN_DIR` and `PATH` still reach a shell, and a launch's own value still wins over both. The
  engine takes `PATH` from its given base, not from the process.
- The package tests start libghostty through one shared entry, which gives it the resources directory.
- A libghostty start that fails still shows the app's launch failure message.
- A debug build started with `UNITERM_PLACE_NAMES=off` asks for no place names.
- The check script fails on a `setenv`, `unsetenv`, or `putenv` call in code linked into the app or the package test
  process. It leaves out vendored code and separate executables by rule, and allows M1's regression test and the
  `uniterm` command's loader scrub.
- A test that gives the engine zsh gets zsh for a new shell and for a replay, whatever the developer's own shell is.
  A test that gives the engine a script as its shell gets the script for a new shell, for a replay, and for a new
  session after a palette change.
- The results of three full package runs are recorded in the As built block, with any "local hostname" failure.

**As built:**

- The app's start order is now: libghostty's start with the resources directory and the scrub list, then the
  snapshot from `environ`, then the `UNITERM_` debug variables read from that snapshot, then the first AppKit object.
  The app builds its engine from the start and the snapshot, with no shell. A start whose code is not zero makes the
  engine throw `initFailed`, which reaches the existing launch failure message. A package test proves the throw and
  that no config is written. No test drives the alert itself.
- The snapshot keeps exact bytes, and each value reaches the surface as bytes. A probe launches with a value that is
  not valid UTF-8, and its shell sees the same bytes. `PATH` is the exception: the engine reads it as text and hands it
  back as a per-surface variable, so a `PATH` that is not valid UTF-8 would reach a shell with U+FFFD in it. See the
  Decision Log.
- The start entry throws for a second call with another resources directory, and for a call after something else
  started libghostty. Package tests start libghostty through one shared test target. Only M1's probes, each in a process
  of its own, start it another way.
- `ShellPick` reads the filtered base. A test whose base marks a terminal start, with a noting script as `SHELL` and
  `GHOSTTY_MAC_LAUNCH_SOURCE=app`, gets the script. It failed with `ShellPick` reading the unfiltered base, where it
  got the developer's login shell instead. It skips in a test process started by launchd.
- Nothing outside the terminal engine inherits the process environment, so keeping the scrubbed variables in the
  process changes no other child. The media helpers and the child guard start with a fixed `PATH` alone. Exec drivers
  start from the user database and a fixed `PATH`. No other code reads `environ`.
- `make check-no-setenv` runs the check's self-test and then the check, and `make check` runs it. It leaves out the
  executable targets in `Package.swift`, the vendored Janet files, and the folders it never scans, `Helpers/` and
  `UITests/`. Each allowance is pinned to its file and its count of uses, so a stale one fails.
- Which new tests could fail on the old code was settled by reading it, not by running it, since its engine API
  differs. The old engine exported `GHOSTTY_RESOURCES_DIR` into the process, took `PATH` from the process, and read its
  snapshot through Foundation. So the untouched-environment probe, the `PATH` check, and the exact-bytes probe would
  each fail there.
- The `LANG` probe needs a system locale with both a language and a region, as M1's check does.
- Three full `caffeinate -dimsu make test-package` runs, one after another on 2026-12-11, on the same tree with no edit
  between them. Each took about 17 minutes. No run had a failure, and none reported the local hostname:
  - Run 1: 7066 tests, 47 skipped, 0 failures, then the 4 log store tests, 0 failures.
  - Run 2: 7066 tests, 48 skipped, 0 failures, then the 4 log store tests, 0 failures.
  - Run 3: 7066 tests, 48 skipped, 0 failures, then the 4 log store tests, 0 failures.
  - The one extra skip in runs 2 and 3 is `TextAsideLoadTests/testTheStandbyPageIsVisibleToWebKitAsAShownPageIs`,
    which skips when its window is not on screen.
  - Three clean runs do not prove an intermittent failure gone. They only failed to show one.
- After those runs, the review's fixes changed only comments, one test's failure message, the check script, and
  `spec/`. No production behavior changed, so the full suite was not rerun. The touched test classes and the check
  script's self-test passed on the final tree.

## Decision Log

- 2026-11-27: Filed as a draft from bug triage. Both bugs trace to the process-wide environment edits. Nothing is
  decided.
- 2026-12-05: Two more bug files about the same test crash now point here. The user chose to fix them through this
  proposal, with no interim test-side fix.
- 2026-12-08: Review start: 2 milestones, 0 settled decisions, 2 risks, no `Live after` lines, no queue rows, no
  out-of-scope statements. The user asked for an autonomous review of the open question. Baseline is the commit "Hand
  the remaining scrubbed-environment test bugs to the engine environment proposal".
- 2026-12-08: (autonomous, addition) The engine builds each child's whole environment and hands it over through a
  libghostty patch. libghostty starts once in `main`, takes the resources directory there, and copies the environment
  it reads. uniterm calls no `setenv` or `unsetenv`. Converged in one pass. The additions are the copy at start and
  the check script against `setenv` calls. M1's first check is answered: the pinned libghostty has no per-child
  environment option.
- 2026-12-08: (autonomous, addition) The engine takes an optional shell, writes it into its generated config, and gives
  replay the same value. The replay half is the addition: replay's shell pick was never caused by a process edit. The tests give zsh, and the app gives none. Converged in one pass. Dissent left standing: the critic
  called "uniterm always picks the shell, passwd entry first" the most correct option. It changes the app's shell for
  a uniterm started from a terminal, so it waits for the user.
- 2026-12-08: (autonomous) Risks rewritten. "libghostty has no per-child environment option" is now a fact, so its
  risk is replaced by the pin-move risk. Two risks added: a variable libghostty used to settle, and the unexplained
  "local hostname" failure.
- 2026-12-08: (autonomous) Coherence review, first pass. Three fixes to the environment decision. Only the filtered
  base replaces libghostty's base, and uniterm's variables stay `env_vars`, since libghostty overwrites
  `GHOSTTY_BIN_DIR`, `PATH`, and `TERM_PROGRAM` after the base. The patch swaps the base inside libghostty's own
  function, so uniterm copies none of libghostty's removals. The patched start takes the scrub list as an input. Six
  findings became M2 checks.
- 2026-12-08: (autonomous) Coherence review, re-check pass: converged, with no design-level finding. Four findings
  became M2 checks. Risk review: every risk carries a likelihood, an impact, and a mitigation. No one-way door and no
  version skew, since libghostty ships inside the app and a redeploy reverts the change.
- 2026-12-08: Review gate: kept all. The user kept the patch with the copy at start, the shell input for tests with
  the app's pick unchanged, and the check script. The user chose to rewrite M1 as the libghostty patch and keep the
  engine, app, and test work in M2. M1 used to read "The per-child environment option is settled", with a check that
  the user rules on the result. The review answered it: the pinned libghostty has no such option.
- 2026-12-08: The settled decisions were split by who decided. The user's two gate picks are recorded in the options'
  own words. The mechanism under each stays the review's. A wrong claim was corrected: no proposal decided the startup
  scrub of inherited variables. It shipped in the commit "Give shells a clean environment that names uniterm as the
  terminal". UTERM-023 covers only the `uniterm` command's loader scrub.
- 2026-12-08: The user accepted the proposal. No decision earns an ADR. The one rule that reaches past the engine is
  that uniterm never edits its process environment, and the check script guards it.
- 2026-12-09: Scheduled as UTERM-074 M1-M2 in queue.md.
- 2026-12-11: (run best guess) The patch is the eighth, since "Scroll without writing" landed as the seventh after the
  review. "How the patch and the engine divide the work" said "The patch would be the seventh that uniterm carries."
  M1 said "The seventh patch, with the checks that prove it." Both now say eighth.
- 2026-12-11: (run best guess, override pending) "How the engine shapes the environment its children see" says "a
  seventh libghostty patch". The patch is the eighth. The user's text stays until the user answers.
- 2026-12-11: (run best guess) The start is a second entry, `ghostty_init_with_options`, beside `ghostty_init`, which
  stays as the start with no options. Both copy the environment, so the copy needs no caller change. The copy is taken
  before libghostty reads anything, and again after its locale step, so it holds the `LANG` libghostty chose. The
  first copy is kept until libghostty ends, since the temporary folder's path points into it.
- 2026-12-11: (run best guess) A surface's base is marked by its own flag, not by a null pointer, so an empty base is
  valid. A base variable with an empty name or a name holding `=` is skipped with a warning, since Zig's environment
  map asserts on one.
- 2026-12-11: (run best guess, override pending) Until M2, the engine hands each child a snapshot of the process
  environment, taken as the session starts. This crosses the user's 2026-12-08 split, which kept the engine, app, and
  test work in M2 and made M1 the libghostty patch alone. It was needed because the patch makes libghostty keep its own
  copy from its start. A `SHELL`, `ZDOTDIR`, or scrub that a test sets after that would no longer reach a shell, and
  the scrubbed environment test failed, while M1 must leave the suite passing. An internal switch lets a test pick
  libghostty's copy or a base it builds. M2 replaces the snapshot with the filtered one taken once after the start. M1's
  goal line said "The eighth patch, with the checks that prove it." It now names the snapshot. The user rules on
  whether this engine change may ship with M1.
- 2026-12-11: (run best guess) "How the patch and the engine divide the work" said "The cause of the test crash is
  traced to source, and not yet run as a probe." M1's regression probe ran it: on the build without the new patch,
  the process died as its second engine loaded its config, right after the `unsetenv`. The sentence now says so.
- 2026-12-11: (run best guess) The checks of libghostty's start run each probe in a fresh `xctest` process of the same
  test bundle, started by the test with the environment it needs. A Makefile pass, as the log store tests use, would
  need the environment set in the Makefile and would not run under `make test-package-select`.
- 2026-12-11: The work-queue run updated "Who picks the shell a new terminal runs" to the user's decision of 2026-12-10,
  recorded in the bug "A new tab and a restored tab can run different shells", section "Decision, 2026-12-10". The
  decision's text before said that uniterm passes no command for a plain shell, and libghostty picks the app's shell:
  the user's choice of 2026-12-08. The user's decision of 2026-12-10 reads: "uniterm picks the shell for new tabs and
  restored tabs alike, with one function that copies libghostty's rule. No shell changes for a new tab. The pick is
  explicit, and the two cannot disagree." The 2026-12-08 choice moved to the options not taken. The engine's optional
  shell for tests and replay moved to "How a given shell reaches libghostty", as mechanism.
- 2026-12-11: (run best guess) "How a given shell reaches libghostty" said "The engine writes the given shell into the
  config it generates, as the command." and "a config rebuilt after a palette change still names it." Since the user's
  2026-12-10 decision, the engine hands each shell surface its command: the given shell, or `ShellPick`'s result. The
  generated config names none. The decision now says so. A risk was added that `ShellPick` drifts from libghostty's
  rule when the pin moves.
- 2026-12-11: (run best guess) The app's base keeps exact bytes. Foundation's view of the environment turns each byte
  that is not valid UTF-8 into U+FFFD, while libghostty's own copy keeps them. So the snapshot is read from libc's
  `environ` in `main`, right after the start and before AppKit starts a thread, and each value travels to the surface
  as bytes. "How the patch and the engine divide the work" now says so.
- 2026-12-11: (run best guess) The public start entry, `TerminalEngineStart.start`, takes only the resources
  directory. The scrub list is fixed inside it, from `InheritedEnvironment`. A second call with another directory
  throws, and so does a call after something else started libghostty, as M1's probes do in their own process. The M1
  reviewer noted that a late start with other options returned the first result silently.
- 2026-12-11: (run best guess) "How the patch and the engine divide the work" said "The `uniterm` command's loader scrub
  is the one exception". M2's check said the script "allows M1's regression test". The script allows both, each pinned
  to its file and its count of uses. Both texts now name both.
- 2026-12-11: (run best guess) The engine keeps one internal switch for M1's probes: a test may set the filtered base
  to nil, so a child starts from libghostty's copy, or to a base of its own. The interim process snapshot is gone.
- 2026-12-11: (run best guess) The given-shell check uses a script as its second shell, beside the zsh every other
  test gives. A script no developer has as a login shell proves the given shell runs, for a new tab, a replay, and a
  session after a palette change. A real `/bin/bash` login shell would read the developer's own startup files, which
  the tests' sandbox exists to prevent. M2's check said "After a palette change, a new session still runs the given
  shell", next to the zsh checks. The palette change is proven with the script, not zsh, so the check now says which
  part uses which.
- 2026-12-11: (run best guess) The engine reads the base's `PATH` as text, and hands it to each surface as a
  per-surface variable, as it handled the process's `PATH` before. A `PATH` byte that is not valid UTF-8 would reach a
  shell as U+FFFD. Carrying `PATH` as bytes would mean making the launch's variables bytes too, for a case no real
  `PATH` hits. Revisit if one does. "How the patch and the engine divide the work" said the snapshot carries "each
  value's exact bytes", with no exception. It now names `PATH` as the exception.
- 2026-12-12: (run best guess) M2 replaced M1's interim snapshot with the filtered base, in the same queue row. So no
  engine change ships with M1 alone, and the pending ruling on whether one may is moot. M1's goal line keeps its
  amended wording, as the record of that interim state.
- 2026-12-12: (run best guess) "Who picks the shell a new terminal runs" carried a sentence the run had added under the
  user's three sentences: "The copy can drift from libghostty's rule when the pin moves. See Risks." It was not part of
  the user's decision, so it was removed. The Risks section still carries that drift.
- 2026-12-12: Implemented. M1 and M2 are built and reviewed. One pending override waits on the user, under "How the
  engine shapes the environment its children see". The terminal, map, tab, and REPL UI classes did not run, and stay
  a check left to the user.
- 2026-12-11: Pending override answered by the user, on "How the engine shapes the environment its children see": fix
  the text to what is true. Correction of fact. It said: "uniterm stops editing the process environment, and carries a
  seventh libghostty patch to do it. The engine hands each shell a filtered base environment." The patch is the
  eighth, since "Scroll without writing" landed as the seventh after the decision was made. No pending override
  remains.

## References

- The bug "The terminal engine changes the app's own environment"
- The bug "A terminal test ends the test process with no result under `make test-package-select`"
- The bug "The scrubbed-environment terminal test crashes when the run's environment holds a variable it scrubs"
- The bug "The scrubbed environment test crashes the test process when a scrubbed variable was set at launch"
- UTERM-023: loader variables and the startup scrub
- UTERM-046: deterministic package test flakes
