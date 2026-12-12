# UTERM-079: A Tab Can Run the uniterm Command

**Status:** draft
**Created:** 2026-12-10
**Updated:** 2026-12-10

## Dependencies

- UTERM-003, which makes a symlink to the app's helper the designed route for `uniterm run`

## Impacts

None known.

## ADR Deviations

None.

## Summary

A user who follows the examples can run `uniterm run` from a uniterm tab. The docs name the install step. The default install folder reaches `PATH`. Which uniterm a tab's command talks to is a decision the user made on purpose.

## Motivation

`examples/menu-bar/menu-bar-icon.janet`, `examples/presenter/presenter.janet`, and `docs/scripting.md` say to run `uniterm run` from a tab. A fresh tab answers "command not found".

- The command lives at `Contents/Helpers/uniterm`. A pane's `PATH` is the app's, without uniterm's own folder.
- The app menu has Install Command Line Tool. It writes a symlink into a folder the user picks, `~/.local/bin` by default. A search of `docs/`, `README.md`, `examples/`, and `App/` finds the title only at `App/AppDelegate.swift:1096`. No doc names the step.
- `ScriptCommandInstaller.swift` lists `~/.local/bin` among the usual `PATH` folders, so the installer's `PATH` note never prints for the default. A stock `PATH` does not hold that folder. A docs-only fix still ends in "command not found".
- No Swift source in the app sets `UNITERM_SOCKET` for a pane. A tab in a second uniterm reaches the first one through the well-known address. UTERM-003's entries on this are work-queue best guesses, not decisions the user made. The project rule on applet attributes makes hidden state flow a decision for the user.
- `Contents/Helpers` also holds `ImageDecoder` and `DocumentDecoder`. Putting the folder on every pane's `PATH` shows them to every shell.
- `docs/scripting.md` uses `uniterm open` and `uniterm ask` from a terminal before its first `uniterm run`. The install step must come before those.

The bug is filed as `spec/bugs/20261206-examples-say-uniterm-run-and-a-tab-has-no-such-command.md`.

## Design Decisions (Settled)

None yet.

## Design Decisions (Open)

### How does a default-folder install reach `PATH`?

- Docs tell the user to add `~/.local/bin` to `PATH`, beside the install step. The installer is unchanged.
- The installer prints its `PATH` note whenever the folder is not on the app's `PATH`, including when it made the folder. This amends the "usual folders" list in UTERM-003.
- The default folder moves to one on a stock `PATH`. `/usr/local/bin` needs admin rights.
- A pane's `PATH` gains a folder that holds only the command. Every shell's environment changes.

### Does a pane get `UNITERM_SOCKET`?

Candidates, with "no change" first:

- No. A tab in a second uniterm reaches the first one unless the user passes `--socket`. Plain behavior, and the docs say so.
- Yes. Each pane names its own app's socket, so a tab talks to the app it runs in. This is an attribute that flows to the pane's programs from the host, so it is the user's call.

### Where do the docs put the install step?

- Before the first use of `uniterm open` or `uniterm ask` in `docs/scripting.md`, and in both example headers.
- At the first `uniterm run` only. The earlier uses stay unexplained.

## Risks

- **A docs test tied to a literal string checks nothing** — likelihood: high, impact: medium. Mitigation: the test reads the menu title from `StandardCommands.swift`, as `ProgramBudgetDocsTests` ties its docs to code constants.

## Milestones

### M1: Name the install step and settle `PATH`

**Status:** NOT STARTED

Milestones wait for the open questions above.

- The docs and both example headers name the install step in the order the last question settles.
- A fresh tab on a stock `PATH` that followed the docs runs `uniterm run`.
- A package test ties the docs to the menu title.

## Decision Log

- 2026-12-10: Drafted from the bug file after a triage run. The user chose to open a proposal over fixing it now.

## References

- `spec/bugs/20261206-examples-say-uniterm-run-and-a-tab-has-no-such-command.md`
- UTERM-003: how `uniterm run` reaches the app
