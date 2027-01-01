# A printed relative path that starts with a symbol links a path at the root

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Observed:** 2026-12-31, while printed paths were made to link through symbols and emoji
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

## Decided 2026-12-31

The user chose a boundary rule in the pattern: a link starts only at the start of the line, after a space, or after an
opening quote or bracket. A path that would start right after any other character links nothing.

The user also ruled that questions about paths, links, symbols, emoji, and bytes that are not text are correctness
questions. A printed link names the path the text shows, and a doubtful case is refused or not linked.

## Fix on 2026-12-31

Where a printed path or `file:` link may start:

- At the start of the line, or after a space, a tab, or a cell with nothing in it. A space that `\` escapes does not
  count.
- After that space, behind any of these: quotes, opening brackets, a table border, `|`, a shell redirect such as `2>`,
  or `#!`.
- After `=` or an opening bracket, with or without a quote, when no slash comes earlier in the same word.
- After `","` or `':'` between two quoted strings.

It links nothing after any other character, so the rest of a link that was cut short is no link of its own.

A path also links nothing when its name goes on past what a link takes:

- a backslash, or an opening bracket that is not a line number such as `(3,5)`
- a superscript or other number that is not a digit
- a space or a mark that is not ASCII and cannot be seen, a lone joiner, or a lone skin tone
- `"`, a backtick, `^`, `|`, `<`, `>`, a closing bracket, or punctuation outside ASCII, with more of a name right after it

A comma, an apostrophe, U+2019, a table border, a space, and a trailing symbol end a link as the earlier decisions say.
So `/tmp/Copy (2)/c.txt` links `/tmp/Copy`, `/tmp/My 🎉Party` links `/tmp/My`, and `/tmp/50°` links `/tmp/50`.

Found and fixed with it:

- Ghostty searched a slice of the line after each link, so the pattern could not see what stood before the next one.
- A dotted path with a space stopped partway through a later folder, so `~/.config/My App/config` linked
  `~/.config/My App/`.
- The underline stopped at a wide character and could start at the empty half of an emoji.
- A click on a `file:` link with `%2F` opened the file inside a folder. It is now refused.
- A click opened a path whose flag tags draw as the plain black flag. Only England, Scotland, and Wales pass.

Web addresses link as before.

Files changed:

- `ThirdParty/ghostty-patches/016-link-path-symbols.patch`, in Ghostty's `url.zig`, `StringMap.zig`, `render.zig`, and
  `renderer/link.zig`, with their tests.
- `Packages/UnitermKit/Sources/TerminalApplet/TerminalLinks.swift`.
- `TerminalLinkTargetTests.swift`, `TerminalLinkClickTests.swift`, and `TerminalSessionIntegrationTests.swift`.
