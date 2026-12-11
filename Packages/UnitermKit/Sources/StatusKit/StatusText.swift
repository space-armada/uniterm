import Foundation

/// Cleans and bounds text before the status queue stores it.
///
/// Status text can come from a program's output, so it is never trusted as typed. Control
/// characters and bidirectional overrides cannot reach a row or the bar.
public enum StatusText {
  private static let ellipsis = "\u{2026}"

  /// Replaces every control character, line separator, and paragraph separator with a space, drops bidirectional overrides and isolates,
  /// trims the ends, and cuts the result to `maximumBytes` of UTF-8 on a character boundary.
  public static func bounded(_ text: String, maximumBytes: Int) -> String {
    var cleaned = String.UnicodeScalarView()

    for scalar in text.unicodeScalars {
      if isBidirectionalControl(scalar) { continue }

      switch scalar.properties.generalCategory {
      case .control, .lineSeparator, .paragraphSeparator:
        cleaned.append(" ")
      default:
        cleaned.append(scalar)
      }
    }

    let trimmed = String(cleaned).trimmingCharacters(in: .whitespaces)

    guard trimmed.utf8.count > maximumBytes else { return trimmed }

    let room = max(0, maximumBytes - ellipsis.utf8.count)
    var kept = ""
    var used = 0

    for character in trimmed {
      let size = String(character).utf8.count
      guard used + size <= room else { break }

      kept.append(character)
      used += size
    }

    return kept + ellipsis
  }

  /// A label as a line of the bar or the history holds it. A label with a right-to-left letter is
  /// wrapped in a first-strong isolate, so it draws in its own direction and cannot reorder the
  /// colon and the text beside it. UAX #9 gives the isolate for text of unknown direction set into
  /// a line. A label with no such letter draws the same either way in a left-to-right line, so it
  /// is left as it is.
  ///
  /// The label was bounded first, which took out any isolate or override of its own.
  public static func isolated(_ label: String) -> String {
    guard label.unicodeScalars.contains(where: isRightToLeftLetter) else { return label }

    return "\u{2068}\(label)\u{2069}"
  }

  /// Whether the first letter with a direction is right-to-left, which is how a first-strong
  /// isolate picks the direction of what it holds.
  static func drawsRightToLeft(_ scalars: String.UnicodeScalarView) -> Bool {
    guard let first = scalars.first(where: { $0.properties.isAlphabetic }) else { return false }

    return isRightToLeftLetter(first)
  }

  /// A letter of a right-to-left script. The ranges are the ones UAX #9 gives the classes R and AL
  /// by default: Hebrew, Arabic, Syriac, Thaana, NKo, and their neighbors, the Hebrew and Arabic
  /// presentation forms, and the two right-to-left ranges of the supplementary plane. A digit or a
  /// mark in those ranges has no strong direction, so only letters count.
  static func isRightToLeftLetter(_ scalar: Unicode.Scalar) -> Bool {
    guard scalar.properties.isAlphabetic else { return false }

    switch scalar.value {
    case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF:
      return true
    default:
      return false
    }
  }

  private static func isBidirectionalControl(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x202A...0x202E, 0x2066...0x2069, 0x200E, 0x200F, 0x061C: return true
    default: return false
    }
  }
}
