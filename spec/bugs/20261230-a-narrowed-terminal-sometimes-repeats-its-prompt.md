# A narrowed terminal sometimes repeats its prompt

**Status:** open
**Triaged:** 2026-12-31 (not reproduced; code read only, see investigation notes)
**Validation:** seen in screenshots. Not confirmed as uniterm's fault, and not reproduced by hand.
**Purpose:** libghostty erases a marked prompt when the terminal resizes, and expects the shell to draw it again, per the
`testAClickOnAPromptWritesNothingWhileInputIsOff` entry in `spec/flaky-tests.md`. So one prompt should remain.
**Reach:** unproven. UI tests meet it by dragging a window to its narrowest. A user who drags a window the same way may too.
**Harm:** unknown. The extra line looks wrong. Nothing seen suggests that typed text or output is lost.

## Observed

After a window is dragged to its narrowest, the terminal sometimes shows a leftover piece of its prompt above the real one:

```
Machine ~ % admin@Manag
admin@Manageds-Virtual-
Machine ~ %
```

Without the fault, only the last two lines show. The prompt is zsh's default, and wraps at that width.

Two runs of the same uniterm in the UI-test VM, on 2026-12-30, differed this way in six pictures:

| Review | Run 1 | Run 2 |
|---|---|---|
| `uterm-017-m1-window-slots-narrow`, four pictures | One prompt | Repeated |
| `uterm-043-m1-suspended-driver-look`, two pictures | Repeated | One prompt |

Three of the six were looked at by eye. The others differ by the same number of pixels in the same size of box.

## Repro

Not reliable yet. Run `WindowSlotUITests` and `ExecPaneUITests` in the VM several times, and compare the pictures whose names
hold `narrow`. To tell uniterm from the shell, drag a stock terminal with the same prompt the same way.

## Fix

None proposed, since the cause is not known. First find out whether the drag sends the shell several sizes, and whether zsh
draws its prompt for one of them after libghostty has already erased the old one.

## Investigation notes, 2026-12-31

Nothing here reproduces the picture. No VM run was made, since both test VMs were in use. The causes below are
**hypotheses** from reading the code.

### What was read and run

- No test asserts on the repeated line. The two classes above only keep the narrow pictures for a person.
- uniterm's side is a pass-through. Each frame change sends libghostty the new size, at
  `Packages/UnitermKit/Sources/TerminalSurface/GhosttySurfaceView.swift:920-922` and `1022-1026`. It adds no debounce and
  writes nothing to the terminal. Scrollback replay is not on this path, since each picture is of a terminal opened in that
  launch.
- The Ghostty source was read at the pinned commit `83fb95624b0439ee660c2679b43b38c8b63769cd`, unpatched. None of the
  patches in `ThirdParty/ghostty-patches` changes the clear or the reflow named below.
- A host zsh 5.9 ran under a pty with a 35-character prompt that carries the integration's marks. Its width was set to 60,
  34, 30, 23, 22, 23, and 80 columns. This shows only what zsh writes. It involves no libghostty, and the guest's zsh was
  not checked.

### The path of one narrowing

1. libghostty coalesces size changes for 25 ms (`src/termio/Thread.zig:31` and `389-405`). A drag that lasts longer sends
   the shell several sizes.
2. `src/termio/Termio.zig:533-553` sets the pty's size, which signals the shell, and then resizes the terminal. It holds
   the lock that output processing takes.
3. `src/terminal/Screen.zig` reflows, and then `clearPromptForRedraw` (called at line 2267, defined at 2360) blanks every
   row from the prompt's start down. The zsh integration marks the prompt `133;A;cl=line` with no `redraw=` option, so the
   clear applies (`src/terminal/Terminal.zig:2178` and `4216`).
4. zsh redraws. In the pty run it moved up by the rows the prompt took in its last draw, at the old width, then erased
   to the end of the screen and wrote the prompt again. Going from 60 to 34 columns it moved up no rows. Going from 23 to
   80 it moved up one.

### What could leave a piece behind (hypotheses)

1. **Output for an older size arrives after the clear.** Bytes that zsh wrote before it saw the newest size can still wait
   in the pty when step 2 resizes the terminal. They are then laid out at a width zsh did not draw for, after the clear
   already ran. zsh's next redraw moves up by its own row count. When the terminal wrapped that prompt into more rows than
   zsh counted, the redraw starts too low, and the first row stays. This fits a fault that comes and goes with timing. It
   is the strongest candidate.
2. **A cleared row stays soft-wrapped.** `clearCells` (`src/terminal/Screen.zig:1855`) blanks cells and leaves the row's
   `wrap` flag. A later reflow (`src/terminal/PageList.zig`, near line 1670) can then join a stale row to the one below it.
   That could explain how the leftover line holds the end of one prompt and the start of another. No sequence that
   produces the exact picture was worked out.
3. **The row counts differ with no race.** Step 4's count and libghostty's reflowed cursor can disagree. In the cases
   traced by hand this leaves blank rows, since the clear has already run. It is unlikely to be the cause alone.

### What would settle it

Record the bytes the child writes, with the terminal's grid at the time each chunk is processed, across one drag that
shows the fault. Feeding that recording to a terminal test tells hypothesis 1 from 2. A drag of a stock Ghostty 1.4 with
the same prompt still tells uniterm from libghostty and zsh.
