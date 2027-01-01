import XCTest

@testable import BrowserModel

final class DownloadNameTests: XCTestCase {
  /// Catches a page-chosen name that climbs out of the folder, hides the file, disguises the
  /// extension, or leaves no name at all. Expected values are written by hand.
  func testSanitizeTable() {
    let long = String(repeating: "a", count: 300)
    let cases: [(name: String, input: String, expected: String)] = [
      ("plain", "report.pdf", "report.pdf"),
      ("unicode", "résumé 履歴書.pdf", "résumé 履歴書.pdf"),
      ("slash", "a/b.txt", "a_b.txt"),
      ("backslash", "a\\b.txt", "a_b.txt"),
      ("climb", "../../etc/passwd", "_.._etc_passwd"),
      ("only dots", "..", "download"),
      ("one dot", ".", "download"),
      ("leading dot", ".bashrc", "bashrc"),
      ("leading dots and space", " .. .profile", "profile"),
      ("leading dot before a mark", " .\u{0301}profile", "\u{0301}profile"),
      ("leading dot before a variation selector", "\u{200B}.\u{FE0F}x.png", "x.png"),
      ("leading dots and spaces before a mark", ". .\u{0301}profile", "\u{0301}profile"),
      ("leading space before a mark", " \u{0301}x", "\u{0301}x"),
      ("rtl override", "invoice\u{202E}fdp.exe", "invoicefdp.exe"),
      ("isolates", "\u{2066}a\u{2069}.txt", "a.txt"),
      ("marks", "a\u{200E}b\u{200F}c\u{061C}.txt", "abc.txt"),
      ("controls", "a\u{0}b\nc\td\u{7F}.txt", "abcd.txt"),
      ("trailing dots", "name...", "name"),
      ("trailing spaces and dots", "name. . ", "name"),
      ("trailing dot joined to the letter before", "x\u{0D4E}.", "x\u{0D4E}"),
      ("reserved", "a:b*c?d\"e<f>g|h.txt", "a_b_c_d_e_f_g_h.txt"),
      ("empty", "", "download"),
      ("only controls", "\u{1}\u{2}", "download"),
      ("only separators", "///", "___"),
      ("only bidi", "\u{202E}\u{202D}", "download"),
      ("long with extension", long + ".pdf", String(repeating: "a", count: 196) + ".pdf"),
      ("long no extension", long, String(repeating: "a", count: 200)),
      (
        "cut ending at a joined dot", String(repeating: "a", count: 196) + "\u{0D4E}." + long,
        String(repeating: "a", count: 196) + "\u{0D4E}"
      ),
      (
        "long with huge tail", "a." + String(repeating: "b", count: 300),
        "a." + String(repeating: "b", count: 198)
      ),
      ("zero width space", "a\u{200B}b.txt", "ab.txt"),
      ("zero width joiners", "a\u{200C}\u{200D}b.txt", "ab.txt"),
      ("byte order mark", "\u{FEFF}x.txt", "x.txt"),
      ("word joiner", "a\u{2060}b.txt", "ab.txt"),
      ("soft hyphen", "a\u{00AD}b.txt", "ab.txt"),
      ("line and paragraph separators", "a\u{2028}b\u{2029}c.txt", "abc.txt"),
      ("hangul fillers", "a\u{3164}\u{115F}\u{1160}\u{FFA0}b.txt", "ab.txt"),
      ("braille blank", "a\u{2800}b.txt", "ab.txt"),
      ("only invisible", "\u{200B}\u{FEFF}\u{3164}", "download"),
      ("long run of spaces", "invoice.pdf          .app", "invoice.pdf .app"),
      ("no breaking spaces", "a\u{00A0}\u{00A0}\u{2003}b.txt", "a b.txt"),
      ("ideographic space", "a\u{3000}b.txt", "a b.txt"),
      ("spaces made by dropped marks", "a \u{200B} b.txt", "a b.txt"),
      ("hidden extension kept", ".gitignore", "gitignore"),
      (
        "multi-byte cut", String(repeating: "界", count: 100) + ".txt",
        String(repeating: "界", count: 65) + ".txt"
      ),
    ]

    for item in cases {
      XCTAssertEqual(DownloadName.sanitize(item.input), item.expected, item.name)
    }
  }

  /// Catches a scalar that shows nothing staying in a name, where it makes the name differ from the
  /// one on screen or leaves a file whose name is blank.
  func testScalarsThatShowNothingAreDropped() {
    let cases: [(name: String, input: String, expected: String)] = [
      ("grapheme joiner", "a\u{034F}b.txt", "ab.txt"),
      ("selector after a letter", "a\u{FE0F}b.txt", "ab.txt"),
      ("selector after a digit that is no keycap", "1\u{FE0F}.txt", "1.txt"),
      ("ideograph selector after a letter", "a\u{E0100}.txt", "a.txt"),
      ("mongolian selector after a letter", "a\u{180B}.txt", "a.txt"),
      ("object replacement", "a\u{FFFC}b.txt", "ab.txt"),
      ("joiner beside one emoji", "a\u{200D}\u{1F600}.txt", "a\u{1F600}.txt"),
      ("tags that spell no flag", "\u{1F3F4}\u{E0061}\u{E007F}.txt", "\u{1F3F4}.txt"),
      ("tags after a letter", "a\u{E0067}\u{E0062}.txt", "a.txt"),
      ("only selectors and joiners", "\u{FE0F}\u{034F}\u{200D}", "download"),
      ("blank stem", "\u{3164}.pdf", "download.pdf"),
      ("blank stem of selectors and spaces", "\u{FE0F} \u{2800}.pdf", "download.pdf"),
    ]

    for item in cases {
      XCTAssertEqual(
        Array(DownloadName.sanitize(item.input).unicodeScalars),
        Array(item.expected.unicodeScalars), item.name)
    }
  }

  /// Catches a scalar that changes what a neighbor shows being taken for one that shows nothing,
  /// which saves the file under a name the user does not see.
  func testScalarsThatChangeWhatShowsAreKept() {
    let cases: [(name: String, input: String)] = [
      ("emoji presentation", "\u{2764}\u{FE0F}.png"),
      ("text presentation", "\u{2764}\u{FE0E}.png"),
      ("keycap", "1\u{FE0F}\u{20E3}.png"),
      ("joined family", "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}.png"),
      ("joined after a selector", "\u{1F3F3}\u{FE0F}\u{200D}\u{1F308}.png"),
      ("joined after a skin tone", "\u{1F469}\u{1F3FD}\u{200D}\u{2695}\u{FE0F}.png"),
      ("subdivision flag", "\u{1F3F4}\u{E0067}\u{E0062}\u{E0073}\u{E0063}\u{E0074}\u{E007F}.png"),
      ("persian non-joiner", "\u{0645}\u{06CC}\u{200C}\u{0631}\u{0648}\u{0645}.txt"),
      ("arabic joiner at a word's end", "\u{0647}\u{200D}.txt"),
      ("sinhala joiner after a virama", "\u{0DC1}\u{0DCA}\u{200D}\u{0DBB}\u{0DD3}.txt"),
      ("bengali joiner before a virama", "\u{09B0}\u{200D}\u{09CD}\u{09AF}.txt"),
      ("ideograph variant", "\u{845B}\u{E0100}.txt"),
      ("mongolian variant", "\u{1820}\u{180B}.txt"),
      ("arabic number sign", "\u{0600}\u{0661}.txt"),
      ("end of ayah", "\u{06DD}\u{0661}.txt"),
    ]

    for item in cases {
      XCTAssertEqual(
        Array(DownloadName.sanitize(item.input).unicodeScalars), Array(item.input.unicodeScalars),
        item.name)
    }
  }

  /// Catches an extension lost because a dot, or the stem, is read by character.
  func testACutOrNumberedNameKeepsItsExtensionByScalar() {
    XCTAssertEqual(
      DownloadName.numbered("x\u{0D4E}.pdf", attempt: 2).unicodeScalars.map(\.value),
      "x\u{0D4E} 2.pdf".unicodeScalars.map(\.value))
    XCTAssertEqual(
      DownloadName.tagged("x\u{0D4E}.pdf", tag: "4F9A2C").unicodeScalars.map(\.value),
      "x\u{0D4E} 4F9A2C.pdf".unicodeScalars.map(\.value))

    let joined = DownloadName.sanitize(String(repeating: "a", count: 300) + "\u{0D4E}.pdf")
    XCTAssertEqual(joined, String(repeating: "a", count: 196) + ".pdf")

    let oneCharacter = DownloadName.sanitize(
      "a" + String(repeating: "\u{0301}", count: 300) + ".pdf")
    XCTAssertEqual(
      oneCharacter.unicodeScalars.map(\.value),
      ("a" + String(repeating: "\u{0301}", count: 97) + ".pdf").unicodeScalars.map(\.value))
  }

  /// Catches a shown name that loses a mark along with the space before it.
  func testRunningLabelKeepsAMarkAfterASpace() {
    XCTAssertEqual(
      RunningLabel.clean("a \u{0301}b", fallback: "Tab").unicodeScalars.map(\.value),
      [0x61, 0x20, 0x301, 0x62])
  }

  /// Catches a cleaned name that still is not a legal name: every result is non-empty, within the
  /// byte bound, and free of separators. The dots at the ends are read as scalars, as the file system
  /// reads them, because a character can join a dot to what stands beside it.
  func testEveryResultIsASafeName() {
    let inputs = [
      "", ".", "..", "/", "\u{202E}", "a/../b", String(repeating: "x.", count: 400),
      String(repeating: "界", count: 400), " ", "...", "a\u{0}", "\u{FEFF}x", " .\u{0301}profile",
      "\u{200B}.\u{FE0F}x.png", "x\u{0D4E}.",
      String(repeating: "a", count: 196) + "\u{0D4E}." + String(repeating: "a", count: 50),
    ]

    for input in inputs {
      let name = DownloadName.sanitize(input)

      XCTAssertFalse(name.isEmpty, input)
      XCTAssertLessThanOrEqual(name.utf8.count, DownloadName.maximumBytes, input)
      XCTAssertFalse(name.contains("/"), input)
      XCTAssertNotEqual(name.unicodeScalars.first, ".", input)
      XCTAssertNotEqual(name.unicodeScalars.last, ".", input)
    }
  }

  func testNumberingGoesBeforeTheExtension() {
    XCTAssertEqual(DownloadName.numbered("a.pdf", attempt: 1), "a.pdf")
    XCTAssertEqual(DownloadName.numbered("a.pdf", attempt: 2), "a 2.pdf")
    XCTAssertEqual(DownloadName.numbered("a.tar.gz", attempt: 3), "a.tar 3.gz")
    XCTAssertEqual(DownloadName.numbered("README", attempt: 2), "README 2")
    XCTAssertEqual(DownloadName.numbered("name.", attempt: 2), "name. 2")
  }

  /// Catches a tag that lands after the extension, which would change what opens the file.
  func testATagGoesBeforeTheExtension() {
    XCTAssertEqual(DownloadName.tagged("a.pdf", tag: "4F9A2C"), "a 4F9A2C.pdf")
    XCTAssertEqual(DownloadName.tagged("a.tar.gz", tag: "4F9A2C"), "a.tar 4F9A2C.gz")
    XCTAssertEqual(DownloadName.tagged("README", tag: "4F9A2C"), "README 4F9A2C")
  }

  func testRunningLabelCleansAPageChosenTitle() {
    XCTAssertEqual(
      RunningLabel.clean("  A \u{202E}title\n\twith  gaps ", fallback: "Tab"), "A title with gaps")
    XCTAssertEqual(RunningLabel.clean("\u{202E}\n", fallback: "Tab"), "Tab")
    XCTAssertEqual(
      RunningLabel.clean(String(repeating: "x", count: 200), fallback: "Tab"),
      String(repeating: "x", count: 80) + "\u{2026}")
  }

  /// Catches a title made only of characters that show nothing, which a dialog would show as blank
  /// in place of its fallback, and a title that shows something and loses a character that draws.
  func testATitleThatShowsNothingIsNoTitle() {
    let blank = [
      "\u{200B}\u{200B}", "\u{200D}", "\u{2060} \u{FEFF}", "\u{FE0F}", "\u{3164}", "\u{2800}",
      "\u{FFFC}\u{AD}",
    ]

    for title in blank {
      XCTAssertEqual(
        RunningLabel.clean(title, fallback: "Tab"), "Tab",
        "\(title.unicodeScalars.map(\.value))")
    }

    for title in ["\u{1F468}\u{200D}\u{1F469}", "a\u{200B}b", "\u{0301}"] {
      XCTAssertEqual(
        RunningLabel.clean(title, fallback: "Tab").unicodeScalars.map(\.value),
        title.unicodeScalars.map(\.value))
    }
  }

  func testDownloadMessagesNameTheFile() {
    XCTAssertEqual(DownloadMessage.finished("a.pdf"), "Downloaded a.pdf.")
    XCTAssertEqual(
      DownloadMessage.failed("a.pdf", reason: "The network connection was lost"),
      "Could not download a.pdf. The network connection was lost.")
    XCTAssertEqual(
      DownloadMessage.failed("a.pdf", reason: "Lost."), "Could not download a.pdf. Lost.")
  }
}
