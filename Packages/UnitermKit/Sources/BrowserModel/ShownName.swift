/// What of a text shows when it names a file. A scalar that shows nothing would make a file's name
/// differ from the one on screen, and one that only changes a neighbor must stay beside it.
public enum ShownName {
  private static let blackFlag: Unicode.Scalar = "\u{1F3F4}"

  /// The tag runs that draw a flag of their own, which are the only ones Unicode recommends: England,
  /// Scotland, and Wales. Any other run draws as the plain black flag and hides its letters.
  private static let flagTags: [[Unicode.Scalar]] = ["gbeng", "gbsct", "gbwls"].map { region in
    region.unicodeScalars.compactMap { Unicode.Scalar(0xE0000 + $0.value) } + ["\u{E007F}"]
  }

  /// The scalars of `text` without those that show nothing or reorder what shows.
  ///
  /// Controls, format characters, line and paragraph separators, and the default ignorable code
  /// points go, as do the blank braille pattern and the object replacement character, which draw
  /// nothing though no property says so. A joiner, a variation selector, or a flag's tags stay where
  /// they change what is drawn beside them.
  public static func scalars(of text: String) -> String.UnicodeScalarView {
    let input = Array(text.unicodeScalars)
    var kept = String.UnicodeScalarView()
    var index = 0

    while index < input.count {
      let scalar = input[index]
      let next = index + 1 < input.count ? input[index + 1] : nil
      index += 1

      if scalar == blackFlag {
        kept.append(scalar)

        if let tags = flagTags.first(where: { input[index...].starts(with: $0) }) {
          kept.append(contentsOf: tags)
          index += tags.count
        }
      } else if !isInvisible(scalar) || changesWhatShows(scalar, after: kept, before: next) {
        kept.append(scalar)
      }
    }

    return kept
  }

  /// True when `text` has something to see besides space. A title or a name that does not is no
  /// title, so whoever shows it uses what it shows for none.
  public static func showsSomething(_ text: String) -> Bool {
    !scalars(of: text).allSatisfy(\.properties.isWhitespace)
  }

  /// The start of `name` within `maximumBytes` of UTF-8, cut between characters. A first character
  /// that alone is over the limit is cut between its scalars, so that something of the name is left.
  public static func prefix(_ name: String, maximumBytes: Int) -> String {
    var kept = ""
    var used = 0

    for character in name {
      let size = String(character).utf8.count
      guard used + size <= maximumBytes else { break }

      kept.append(character)
      used += size
    }

    guard kept.isEmpty else { return kept }

    var partial = String.UnicodeScalarView()

    for scalar in name.unicodeScalars {
      let size = String(scalar).utf8.count
      guard used + size <= maximumBytes else { break }

      partial.append(scalar)
      used += size
    }

    return String(scalars(of: String(partial)))
  }

  /// True for a scalar that draws nothing by itself, or reorders what is drawn.
  private static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    // Signs that are format characters and still draw, such as the Arabic number sign, and the
    // controls that lay out Egyptian hieroglyphs.
    case 0x0600...0x0605, 0x06DD, 0x070F, 0x0890, 0x0891, 0x08E2, 0x110BD, 0x110CD,
      0x13430...0x1343F:
      return false

    case 0x2800, 0xFFFC:
      return true

    default:
      break
    }

    if scalar.properties.isDefaultIgnorableCodePoint { return true }

    switch scalar.properties.generalCategory {
    case .control, .format, .lineSeparator, .paragraphSeparator: return true
    default: return false
    }
  }

  private static func changesWhatShows(
    _ scalar: Unicode.Scalar, after kept: String.UnicodeScalarView, before next: Unicode.Scalar?
  ) -> Bool {
    guard let previous = kept.last else { return false }

    switch scalar.value {
    case 0xFE0E, 0xFE0F:
      // A digit, `#`, and `*` take a selector only as the base of a keycap.
      return previous.properties.isEmoji
        && (previous.value > 0x7F || next == "\u{20E3}")

    case 0xFE00...0xFE0D:
      return takesStandardVariant(previous)

    case 0xE0100...0xE01EF:
      return previous.properties.isIdeographic

    // The Mongolian variation selectors and vowel separator.
    case 0x180B...0x180F:
      return (0x1800...0x18AA).contains(previous.value)

    case 0x200C, 0x200D:
      return isNeededJoiner(scalar, after: kept, before: next)

    default:
      return false
    }
  }

  /// A joiner changes the drawing after a virama, before one, between cursive letters, and between
  /// emoji. The zero width joiner also shapes the one cursive letter it touches.
  private static func isNeededJoiner(
    _ joiner: Unicode.Scalar, after kept: String.UnicodeScalarView, before next: Unicode.Scalar?
  ) -> Bool {
    guard let previous = kept.last else { return false }

    if isVirama(previous) { return true }

    if let next, isVirama(next), previous.properties.isAlphabetic { return true }

    // Marks stand between a cursive letter and the joiner without changing how the letters join.
    let base = kept.reversed().first { $0.properties.generalCategory != .nonspacingMark }
    let joinsBefore = base.map(isCursiveLetter) ?? false
    let joinsAfter = next.map(isCursiveLetter) ?? false

    if joiner == "\u{200C}" { return joinsBefore && joinsAfter }

    if joinsBefore || joinsAfter { return true }

    guard let next else { return false }

    return isPictograph(next) && (isPictograph(previous) || previous == "\u{FE0F}")
  }

  private static func isVirama(_ scalar: Unicode.Scalar) -> Bool {
    scalar.properties.canonicalCombiningClass == .virama
  }

  private static func isPictograph(_ scalar: Unicode.Scalar) -> Bool {
    scalar.properties.isEmoji && scalar.value >= 0x2000
  }

  private static func isCursiveLetter(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x0600...0x08FF, 0x1800...0x18AA, 0xA840...0xA87F, 0x10AC0...0x10AFF, 0x10B80...0x10BAF,
      0x10D00...0x10D3F, 0x10F30...0x10F6F, 0x1E900...0x1E95F:
      return scalar.properties.isAlphabetic
    default:
      return false
    }
  }

  /// The bases of Unicode's standardized variation sequences: ideographs, symbols, the digit zero,
  /// East Asian punctuation, and the letters of Myanmar, Phags-pa, and Manichaean.
  private static func takesStandardVariant(_ scalar: Unicode.Scalar) -> Bool {
    if scalar.properties.isIdeographic { return true }

    switch scalar.properties.generalCategory {
    case .mathSymbol, .otherSymbol: return true
    default: break
    }

    switch scalar.value {
    case 0x30, 0x3001, 0x3002, 0xFF01, 0xFF0C, 0xFF0E, 0xFF1A, 0xFF1B, 0xFF1F, 0x1000...0x109F,
      0xAA60...0xAA7F, 0xA840...0xA87F, 0x10AC0...0x10AFF:
      return true
    default:
      return false
    }
  }
}
