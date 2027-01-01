# A link in printed text stops at some characters and names another path

**Status:** fixed 2026-12-31
**Fixed:** 2026-12-31
**Purpose:** a Command-click on a path in a terminal pane opens that file. The hover shows the target, and the click
opens exactly what was shown, per UTERM-015 "Who may open by terminal click", lines 433 to 443 (autonomous, lines 1099
to 1102), and [UTERM-018](../proposals/UTERM-018-open-in-nearest-capable-pane.md) line 647.
[ADR-19](../adr/ADR-19-exact-file-names.md) P1, lines 22 to 24, has uniterm act on the exact name it was given.
**Reach:** a user who Command-clicks a printed absolute path that holds an emoji, a symbol such as `°` or `→`, or a byte
that is not text. A comma, an apostrophe, and parentheses after a space still end a link.
**Estimate:** medium, a Ghostty patch with its tests, a change to `TerminalLinks.swift`, and an integration test. Open
design calls: whether U+FFFD is taken and what a click on it does, and how a click treats the joiner and tag characters
inside an emoji. See "Sweep triage on 2026-12-31".

## Observed

The terminal finds paths in printed text with a pattern. The pattern stops at characters it does not know, so the link
can name another path than the one printed.

| Printed | Link | How checked |
|---|---|---|
| `/tmp/report` + an emoji + `.txt` | `/tmp/report` | Hovered and opened on a real surface |
| `/tmp/Copy (2).txt` | `/tmp/Copy` | The pattern alone |
| `/tmp/50°.csv` | `/tmp/50` | The pattern alone |
| `/tmp/a→b/c.txt` | `/tmp/a` | The pattern alone |
| `/tmp/dir/a` + the byte FF | `/tmp/dir/a` | Hovered and opened on a real surface |
| `/tmp/dir/b` + U+FFFD + `.txt` | `/tmp/dir/b` | Opened on a real surface |

The terminal draws a byte that is not text as U+FFFD, and the pattern stops there. So the last two rows are one fault.
They were run for [paths repaired before uniterm sees
them](20261224-paths-repaired-before-uniterm-sees-them-can-open-another-file.md), on 2026-12-28.

When a file with the shorter name exists, a Command-click opens it. When none exists, the click opens nothing useful.

## Is it a bug?

For: ADR-19 P1 says uniterm uses the exact name it was given, and "Copy (2)" is the name Finder gives a copy.

Against: plain text has no mark for where a path ends, so every terminal guesses. The hover shows the shortened path
before the click, and a click opens only what the preview showed. A program can print an exact link with OSC 8.

## Cause

`path_chars` and the branches that use it, in Ghostty's `src/config/url.zig` at the commit in `ghostty.pin`.
`TerminalApplet.openLink` then opens the text it is given.

## Options

1. Leave it. The hover is the guard.
2. Refuse a click when the text goes on past the link without a space, and say why.
3. Widen the pattern in a Ghostty patch, to take letters and symbols outside ASCII. Parentheses and spaces stay a guess.

## Sweep triage on 2026-12-30: needs design

Nothing was built or run. The rows marked as run on a real surface come from 2026-12-28.

### Trace

At the pinned commit, `path_chars` in `src/config/url.zig`, lines 39 to 41, is `\w` and a set of ASCII marks. `\w`
takes letters and digits of any script, so an accented letter does not cut a path. An emoji, `°`, `→`, U+FFFD, `,`, and
`'` are not in the set. No Ghostty patch in `ThirdParty/ghostty-patches` changes the pattern. Upstream's own test at
lines 464 to 467 expects `/tmp/foo bar,baz` to link as `/tmp/foo bar`.

uniterm gets only the link's text, so `TerminalLinkTarget.classify` cannot tell that the path was cut.

### Recorded decisions and tests

No Decision Log entry or ADR says where a printed path ends. ADR-19 C1, lines 30 to 32, does not cover the cuts in the
table above, since the screen still holds the characters that follow each one. It may cover the byte FF being drawn as
U+FFFD, but not the cut there.
`testCommandHoverAndClickReportTheLinkTextAsPrinted` in `TerminalSessionIntegrationTests.swift`, line 1899, uses only
ASCII paths that the pattern takes whole.

### Notes on the options

- Option 2 needs the text after the link, which the open action does not carry. A path followed by a comma or a closing
  quote in a sentence also goes on without a space, so those clicks would be refused unless the rule excepts them.
- Option 3 does not reach `,` or `'`, which are ASCII. A pattern that takes every symbol also takes U+FFFD. A click on
  `a` + the byte FF would then open the file really named with U+FFFD, unless uniterm refuses it. That is the call the
  other bug describes. Box-drawing characters are symbols too, so a path against a table border would take the border.

Recommendation: option 3, for emoji and for symbols and punctuation outside ASCII, without box-drawing characters. It
is the one option that opens the printed file. Take U+FFFD into the link, so that it names the whole printed
text, and settle whether it then opens together with the other bug.

## Critique 2026-12-30

A second reading upheld the report. It read uniterm's code, the specs, and `url.zig` at the pinned commit, and ran the
pattern in Ruby's Onigmo with one lookbehind removed from the bare relative branch. Ghostty uses Oniguruma, so a result
for U+200D may differ. No real surface was tried.

Two design calls for a wider pattern, which the triage above leaves out:

- Closing punctuation. Widening breaks links that are exact today. `‘/tmp/x.txt’`, `“/tmp/x.txt”`, `/tmp/x.txt…`,
  `/tmp/x.txt。`, and `（/tmp/x.txt）` each link the path alone now, and take the closing mark once widened.
  `/tmp/a.txt→/tmp/b.txt` joins two correct links into one, and `/tmp/dir — moved` becomes one link. The same marks
  occur inside names, so no rule is right for both.
- Joined emoji. A name with two emoji joined by U+200D still cuts at the joiner. When the pattern takes U+200D,
  `classify` refuses the link as `.format`, in `isShowable` of `TerminalLinks.swift`. `TerminalLinkTargetTests.swift`,
  lines 117-122, asserts that refusal for U+200B.

Corrections to the triage above:

- "The one option that opens the printed file" is too strong. A comma, an apostrophe, and `Copy (2)` stay cut under
  option 3. Those are three of the five kinds the `Reach:` line names.
- The rest of a cut path can be a link too. `/tmp/50°/c.txt` also yields `/c.txt`, a path at the root.
  `/tmp/Copy (2)/c.txt` does so even with a wider pattern.
- The set of characters is repeated in both lookaheads and both patterns for a segment with a space, at lines 51-64 of
  `url.zig`. A change to `path_chars` alone is not the whole patch.
- Upstream's tests expect a stop at a comma, for `/tmp/foo bar,baz` and `src/foo.c,baz.txt`. They are Ghostty's tests
  and no contract of uniterm's. A change for a comma breaks them.

On whether it is a bug: the hover rule limits what a click may open, and does not say a shortened path is right. ADR-19
C1 leaves out a loss inside uniterm. Counting the linked libghostty as part of uniterm is the critic's reading, and
nothing records it.

The paths-repaired bug bears on U+FFFD only. A pattern that takes U+FFFD makes that bug's text case reachable. The
other characters do not depend on it.

## Decided 2026-12-31

The user answered on 2026-12-31: the link pattern takes an emoji or a symbol inside a path, and never takes one at the
end of a link. So a closing quote or an ellipsis after a path stays out. A comma and an apostrophe still end a link. It
is a patch to Ghostty's link pattern.

Still open: whether U+FFFD is among the symbols taken, which
[paths repaired before uniterm sees them](20261224-paths-repaired-before-uniterm-sees-them-can-open-another-file.md)
bears on.

## Sweep triage on 2026-12-31: needs design

No Ghostty build and no test run. The pinned `url.zig` was fetched and its pattern was run in Ruby's Onigmo, without
one variable-length lookbehind of the bare relative branch. Ghostty uses Oniguruma. The pin and the patches still leave
`url.zig` alone, so the real-surface rows under "Observed" stand. Every cut in that table showed again in the probe.

### Settled by "Decided 2026-12-31"

- The pattern is widened. There is no refusal of cut links in general.
- Closing punctuation stays out, since it is neither an emoji nor a symbol.
- A comma, an apostrophe, U+2019 as in `Bob’s.txt`, a dash, and `Copy (2)` stay cut. So does a name that ends in a
  symbol or an emoji, such as `/tmp/50°`.
- Box-drawing characters are symbols, so the words take one inside a path. The end rule keeps a closing table border
  out. `/tmp/x.txt│next`, with no spaces, becomes one link. Worth confirming when the calls below are asked.

### Open design calls

U+FFFD. It is a symbol by Unicode's category, and the Decided section holds it open.
[ADR-19](../adr/ADR-19-exact-file-names.md) does not settle it: nothing records whether C1 covers a byte the linked
libghostty replaced.

- Recommended: take it anywhere in a path, the end included, and refuse a click on a plain path that holds it, saying
  why. No wrong file opens. A file really named with U+FFFD stays unopenable by click. It needs an exception to the end
  rule, or the byte FF row above still cuts.
- Leave it out. Both rows with U+FFFD or the byte FF keep opening the shorter name.
- Take it and open. A name with a bad byte then opens the file really named with U+FFFD, which is the text case of
  [paths repaired before uniterm sees
  them](20261224-paths-repaired-before-uniterm-sees-them-can-open-another-file.md).
- Take it and ask before opening. The user has to judge which file is meant.

Joined emoji. The pattern must take U+200D, and the tag characters of a subdivision flag, to take such an emoji.
`isShowable` then refuses the link as `.format`, so the click needs a rule.

- Recommended: allow them only inside a well-formed emoji sequence, and refuse them anywhere else. The printed file
  opens. A sequence the font cannot join draws as separate emoji, which looks like a name without the joiner.
- Keep the refusal. No wrong file opens, and no such name opens by click.
- Leave the joiner out of the pattern. The link keeps naming another path.

### Judged without a call

- A segment after a space takes a symbol only when it also holds a character the pattern takes today. Otherwise
  `/tmp/build ✓ done` and `/tmp/a → b`, which link the first path alone today, become one link.
- A printed `file:` link takes the same characters. `file:///tmp/a` + an emoji + `.txt` is cut to `file:///tmp/a` today,
  by the scheme branch. Web addresses stay as they are.
- The variation selector U+FE0F is part of an emoji and is taken with it. Ruby's `\w` does not match it.

### Files a fix touches

A new patch in `ThirdParty/ghostty-patches` for `src/config/url.zig` with its tests,
`Packages/UnitermKit/Sources/TerminalApplet/TerminalLinks.swift`, `TerminalLinkTargetTests.swift`, and
`TerminalSessionIntegrationTests.swift`.

## Critique 2026-12-31

A second reading of the code and the specs upheld the report. It ran sketches of a wider pattern in Ruby, whose regex
engine is not Ghostty's, and no Ghostty build. The two open calls above stand. It added two more, so four questions go
to the user together.

1. U+FFFD. Taking it at the end of a link is an exception to the 2026-12-31 answer's own words, "never takes one at
   the end of a link". Without the exception the byte FF row still opens the shorter name. The refusal in
   `TerminalLinks.swift` lands with the pattern change or before it, since a pattern that takes U+FFFD with no refusal
   makes the text case of `20261224-paths-repaired-before-uniterm-sees-them-can-open-another-file.md` reachable.
2. The joiner and tag characters. `isShowable` serves web addresses and OSC 8 `file:` links too, so the rule goes on
   the path side, and the question says that OSC 8 `file:` links get it. It relaxes UTERM-015's refusal of "characters
   that could show as another path", and the comment at `TerminalLinks.swift`, lines 155-157. Leaving the joiner out
   of the pattern goes against the answer, since a joined emoji is an emoji.
3. A segment after a space that holds only symbols. The answer takes a symbol "inside a path", and the triage's rule
   leaves some out, so it is a choice and not a detail. With the rule, `/tmp/My 🎉 Party/x.jpg` still links as
   `/tmp/My`, which is this bug. Without it, `/tmp/build ✓ done`, `/tmp/a → b`, and `/tmp/dir │ next` each become one
   wrong link, where the first path is exact today. The rule breaks no link that is exact today. It is also partial:
   `/tmp/build ✓done` and `/tmp/dir│ next` still become one link.
4. Box-drawing characters. The answer's words cover them, so `/tmp/x.txt│next`, which links exactly today, would
   become one link. The 2026-12-30 triage recommended leaving them out. This confirms the answer and does not reopen
   it.

Which characters are symbols. The answer does not limit symbols to those outside ASCII. A pattern that takes every
symbol, the ASCII `<`, `>`, `|`, `^`, and backtick included, breaks links that are exact today:
`<path>/tmp/x.txt</path>` becomes `/tmp/x.txt</path`, and `cat </tmp/in.txt>/tmp/out.txt` becomes one link. Symbols
outside ASCII keep those exact. The patch's tests pin that.

Also for the fix.

- The end rule treats U+FE0F, U+200D, U+20E3, skin tones, and tag characters as part of the emoji, so no link ends
  partway through one. Ghostty's engine may differ from Ruby's on what a word character is, so the patch's tests
  cover each one in the middle and at the end of a path.
- `file:` shares its character set with the web schemes in `url.zig`, so the patch splits that branch.
- `/tmp/a.txt→/tmp/b.txt` becomes one link. That follows from the answer.
- Commas, apostrophes, and `Copy (2)` stay cut, three of the five kinds the Reach line names. The user settled the
  comma and the apostrophe. Parentheses are named only in an option. The Reach line narrows when the bug closes.

## Decided 2026-12-31, on the four questions

The user answered on 2026-12-31:

- U+FFFD joins a link anywhere in a path, the end included, and a click on such a link is refused with a reason. This
  is an exception to the rule that a symbol never ends a link.
- The joiner and tag characters pass a click only inside a well-formed emoji sequence, for a printed path and for a
  file link a program sends. Elsewhere they are still refused.
- A word after a space joins the link only when it holds an ordinary path character. `/tmp/build ✓ done` links as
  `/tmp/build`, and `/tmp/My 🎉 Party/x.jpg` still links as `/tmp/My`.
- Box-drawing characters do not join a path. This narrows the earlier answer by that group of symbols, so
  `/tmp/x.txt│next` keeps linking `/tmp/x.txt`.

Only symbols outside ASCII join a path. No design call is left open. The refusal for U+FFFD lands with the pattern
change or before it.

## Fix on 2026-12-31

A printed path, and a printed `file:` link, now link through an emoji or a symbol outside ASCII, as long as an ordinary
path character follows. A link never ends in one. U+FFFD, which the terminal draws for a bad byte, joins anywhere. A
click on a path with U+FFFD opens nothing and says why, for an OSC 8 `file:` link too. A joined emoji and a subdivision
flag now open on click, printed or sent as a file link. Any other joiner or tag character is still refused. Web
addresses link as before. So "Observed" holds no longer, apart from `Copy (2)`.

Some links changed beyond the cut paths. A symbol with an ordinary character after it joins even across one space that
follows the symbol, or before a word that starts with it. So `/tmp/build ✓done` and `/tmp/a.txt →/tmp/b.txt` each link
as one path.

The files changed:

- `ThirdParty/ghostty-patches/016-link-path-symbols.patch`, the pattern in Ghostty's `src/config/url.zig` and its test.
- `Packages/UnitermKit/Sources/TerminalApplet/TerminalLinks.swift`, the click rules.
- `scripts/build-ghostty.sh`, so `make test-ghostty-patches` also runs Ghostty's own `url regex` test.
- `TerminalLinkTargetTests.swift`, `TerminalLinkClickTests.swift`, and `TerminalSessionIntegrationTests.swift`.

2026-12-31, later: a word after a space now joins a link only when its first character is an ordinary path character.
`/tmp/a.txt →/tmp/b.txt` links `/tmp/a.txt`, `/tmp/build ✓done` links `/tmp/build`, and `/tmp/My 🎉Party` links
`/tmp/My`. This replaces what "Some links changed" above says about a word that starts with a symbol. A word that
starts with U+FFFD is left out by the same rule.

## Decided 2026-12-31, after the fix, on a word that starts with a symbol

The user answered on 2026-12-31: a word after a space joins the link only when it begins with an ordinary path
character. So `/tmp/a.txt →/tmp/b.txt` and `/tmp/build ✓done` link only the first path, and a folder named
`My 🎉Party` links short. This narrows the earlier answer, under which the word joined when it held an ordinary
character anywhere. It is built as a change of its own after the fix.

## Decided 2026-12-31, after the fix, on a word that begins with U+FFFD

The user answered on 2026-12-31: a word after a space joins the link when it begins with U+FFFD, as it does when it
begins with an ordinary path character. The link then names the whole text, and the click is refused, as for U+FFFD
anywhere else in a path. So `/tmp/My <U+FFFD>x.txt` links whole and does not open `/tmp/My`.

Built 2026-12-31: a word after a space that begins with U+FFFD joins the link, and a click on it is refused.
