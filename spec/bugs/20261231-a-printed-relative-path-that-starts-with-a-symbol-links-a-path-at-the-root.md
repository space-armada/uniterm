# A printed relative path that starts with a symbol links a path at the root

**Status:** open
**Observed:** 2026-12-31, while printed paths were made to link through symbols and emoji
**Validation:** reported by the agent that built that change, from the link pattern's tests. Not run by hand in the
app. It predates that change
**Purpose:** a link in printed text names the path the text shows, and a click never opens another file, per
`spec/proposals/UTERM-015-cross-applet-file-opening.md`.
**Reach:** a person who clicks a printed relative path whose first character is a symbol or an emoji, such as
`🎉/x.txt`. A program's output chooses the text. Whether a file at the shorter path must exist for the click to open
anything was not checked.

## Observed

The pattern for a printed path starts a relative path at an ordinary character. For `🎉/x.txt` it skips the emoji
and links `/x.txt`, which reads as a path at the root. A click would open that path. `/tmp/Copy (2)/c.txt` linking
`/c.txt` is the same kind of fault.

## Fix

Not designed. The pattern lives in the Ghostty patch set, `ThirdParty/ghostty-patches`, and the click-time checks in
`Packages/UnitermKit/Sources/TerminalApplet/TerminalLinks.swift`.

## More inputs reach it, 2026-12-31

Since a word after a space joins a link only when it begins with an ordinary path character, a path that links short
can leave a second link after the symbol. Read from the pattern, not run: `/tmp/My Party 🎉/x.jpg` links
`/tmp/My Party` and would also link `/x.jpg` at the root, and `/tmp/My 🎉Party/x.jpg` would also link `Party/x.jpg`.
