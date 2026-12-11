import CoreText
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

  /// A label as a line of the bar or the history holds it. A label with a right-to-left character
  /// is wrapped in a first-strong isolate, so it draws in its own direction and cannot reorder the
  /// colon and the text beside it. UAX #9 gives the isolate for text of unknown direction set into
  /// a line. A label with no such character draws in the order it is stored, so it is left as it
  /// is.
  ///
  /// The label was bounded first, which took out any isolate or override of its own.
  public static func isolated(_ label: String) -> String {
    guard label.unicodeScalars.contains(where: isRightToLeft) else { return label }

    return "\u{2068}\(label)\u{2069}"
  }

  /// The characters of `label` from left to right as an isolated label draws them. A label with no
  /// right-to-left character draws as stored.
  ///
  /// The order comes from Core Text, which lays out the bar's text too. So this follows the whole
  /// bidirectional algorithm, with its rules for digits and punctuation, and needs no table of its
  /// own. The natural base direction takes the first strong character, by rules P2 and P3 of UAX
  /// #9. A first-strong isolate picks its direction the same way.
  static func drawnOrder(_ label: String) -> String {
    guard label.unicodeScalars.contains(where: isRightToLeft) else { return label }

    var direction = CTWritingDirection.natural
    let style = withUnsafePointer(to: &direction) { value in
      var setting = CTParagraphStyleSetting(
        spec: .baseWritingDirection, valueSize: MemoryLayout<CTWritingDirection>.size,
        value: value)

      return CTParagraphStyleCreate(&setting, 1)
    }
    let attributed = NSAttributedString(
      string: label,
      attributes: [NSAttributedString.Key(kCTParagraphStyleAttributeName as String): style])
    let line = CTLineCreateWithAttributedString(attributed)
    let units = Array(label.utf16)
    var drawn = String.UnicodeScalarView()

    for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
      let range = CTRunGetStringRange(run)
      let stored = String(
        decoding: units[range.location..<range.location + range.length], as: UTF16.self
      )
      .unicodeScalars

      if CTRunGetStatus(run).contains(.rightToLeft) {
        drawn.append(contentsOf: stored.reversed())
      } else {
        drawn.append(contentsOf: stored)
      }
    }

    return String(drawn)
  }

  /// A character of a right-to-left script. The ranges are the ones UAX #9 gives the classes R and
  /// AL by default: Hebrew, Arabic, Syriac, Thaana, NKo, and their neighbors, the Hebrew and Arabic
  /// presentation forms, and the two right-to-left ranges of the supplementary plane.
  ///
  /// It only says that the stored order may not be the drawn order. A digit or a mark in these
  /// ranges counts too, which costs a layout and changes no answer.
  static func isRightToLeft(_ scalar: Unicode.Scalar) -> Bool {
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
