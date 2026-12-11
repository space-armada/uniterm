# A new tab and a restored tab can run different shells

**Status:** fixed 2026-12-10
**Estimate:** small; one non-trivial decision, who picks the shell in the app. The three options differ in what a user
sees, and none is clearly better. The fix would touch `ScrollbackReplay.swift` and `ScrollbackReplayTests.swift`.
Only the second option or a login-shell-first rule also touches `GhosttyTerminalEngine.swift`.
**Validation:** confirmed by reading the code; not reproduced in the running app

## Observed

A uniterm started from a terminal, with `SHELL` set to something other than the user's login shell, runs `SHELL` in a
new tab. A tab restored with its saved output runs the login shell.

Found on 2026-12-08, during the review of UTERM-074.

## Cause

Two places pick the shell, by different rules.

- A new shell passes no command, so libghostty picks. It takes the process's `SHELL` when uniterm was not started from
  the desktop and `TERM_PROGRAM` is set. Otherwise it takes the passwd entry's shell.
- Replay picks in `ScrollbackReplay.loginShellPath()`. It takes the passwd entry's shell first, then `SHELL`.

A uniterm started from Finder gets the passwd shell both ways, so the two agree there.

## Repro

Not run. Start uniterm from a terminal with `SHELL=/bin/bash` and a zsh login shell. Open a tab, run something, quit,
and start uniterm the same way again. Expected: the restored tab runs the shell a new tab runs. Predicted from the code:
the new tab runs bash and the restored tab runs zsh.

## Fix

One design call: who picks the shell in the app.

- uniterm always picks by one rule, the login shell first, for new tabs and replay alike. A uniterm started from a
  terminal then changes from `SHELL` to the login shell.
- uniterm always picks by a copy of libghostty's rule, and replay follows it. Shells do not change. The copy can drift
  when the libghostty pin moves.
- Replay alone switches to libghostty's rule.

On 2026-12-08 the user kept libghostty's pick for the app in UTERM-074, with this difference named. That decision was
about the engine's environment, and it left this bug open.

## Triage notes

Read on 2026-12-10, not run. The code still matches the Cause section. `GhosttyTerminalEngine.swift` passes
`shellCommand: replay?.command`, which is nil for a new shell. For a replay it passes the launcher that
`ScrollbackReplay.loginShellPath()` names. That function reads the passwd entry first and `SHELL` second.

Each option changes what a user can see, so the choice is not trivial.

- Login shell first everywhere: the app must pass the login shell as the command for new tabs. A uniterm started from a
  terminal stops following `SHELL`. This also overrides the user's 2026-12-08 pick in UTERM-074, so it needs the user.
- A copy of libghostty's rule in the app: shells do not change, but the copy can drift when the pin moves.
- Replay alone follows libghostty's rule: it needs the same copy, but only in `ScrollbackReplay`.

The first option also touches the "Applet Attributes" rule in CLAUDE.md, since the shell choice is hidden state that
libghostty derives from the process environment. Raise it with the user as an explicit decision.

A package test can fail before the fix for the second and third options. Give `loginShellPath` its environment and
passwd shell as parameters. Call it with `SHELL=/bin/bash`, `TERM_PROGRAM` set, and a passwd shell of `/bin/zsh`.
Expect `/bin/bash`. The unfixed code returns `/bin/zsh`. The first option needs a test on the engine's command for a new
shell, which may need a seam in `GhosttyTerminalEngine`.

## Decision, 2026-12-10

The user picked on 2026-12-10: uniterm picks the shell for new tabs and restored tabs alike, with one function that
copies libghostty's rule. No shell changes for a new tab. The pick is explicit, and the two cannot disagree.

## Fixed, 2026-12-10

`ShellPick` holds the one rule. The engine reads it once as it starts, and hands the shell to libghostty as the
command of every shell tab, new or restored. `ScrollbackReplay.loginShellPath()` is gone.

The rule is read from libghostty's source at the pinned commit, `Config.finalize` and `launchedFromDesktop`. It has
more parts than this file's Cause section says. A start counts as from the desktop when the parent is launchd, or
when `GHOSTTY_MAC_LAUNCH_SOURCE` is `app`. Otherwise `SHELL` is used when `TERM_PROGRAM` is not empty. Everything
else gets the passwd shell, and `/bin/sh` with no passwd shell. libghostty also counts command-line arguments, and
uniterm always passes it none.

A named shell launches as libghostty's own pick does. `termio/Exec.zig` takes the config's command or the default
through one path: shell integration by the shell's name, then `login` and `exec -l`. So a new tab's shell does not
change.

One difference is deliberate. libghostty takes an empty `SHELL` as the command. Here an empty `SHELL` counts as
unset.

`ShellPickTests/testAUnitermStartedFromATerminalRunsItsShellVariable` failed with the old rule in the new function,
for the reason this bug gives. `TerminalSurfaceTests` pass, 121 with the 4 key translation skips. `TerminalUITests`
pass, 13 of 13.

Not run: the repro in the real app, a uniterm started from a terminal with `SHELL=/bin/bash`. A UI test's app has a
launchd parent, so it cannot take that branch. The copy can also differ from libghostty after a pin bump. libghostty
no longer picks for a shell tab, so nothing would show it.
