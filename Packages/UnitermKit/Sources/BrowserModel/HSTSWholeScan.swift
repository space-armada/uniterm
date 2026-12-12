import Foundation

/// Judges a file past the read bound from its top-level members, fed in windows from one open
/// file. Memory stays at one window plus two small captures, whatever the file's size or its
/// count of members.
///
/// The scan checks the structure of the top-level object. That is the opening brace, each key as a
/// string, a colon after each key, a value after each colon, a comma or the closing brace after
/// each value, and only white space after the object. It finds where every string ends, and it
/// counts brackets to find where a nested value ends.
///
/// It does not check what lies inside a nested value, whether brackets of different kinds pair up,
/// the escapes inside a string, or the grammar of a number or a literal, except for `version`. A
/// key longer than `keyCapture` bytes is never decoded. No such key can be `version` or `list`,
/// since an escape takes at most six bytes for each of their letters.
///
/// A file whose only fault lies where the scan does not look is left untouched when its version is
/// newer. Within the bound, the full scan would set it aside. That errs toward keeping a file that
/// names a newer version.
///
/// A `version` value longer than `valueCapture` bytes is judged without keeping it. When every byte
/// is a digit and the first is not 0, it reads as `Int.max`, as a number past `Int` does within
/// the bound. Anything else is not a whole number.
struct HSTSWholeScan {
  /// The bytes each read of the file takes. It matches the bounded read's chunk.
  static let window = 64 << 10

  /// The most bytes kept of a key token, quotes included.
  static let keyCapture = 64

  /// The most bytes kept of the `version` value.
  static let valueCapture = 32

  private enum State {
    case start
    case keyOrEnd
    case key
    case inKey
    case afterKey
    case beforeValue
    case inString
    case inScalar
    case inNested
    case afterValue
    case afterObject
  }

  private enum Key {
    case version
    case list
    case other
  }

  private var state = State.start
  private var escaped = false
  private var depth = 0
  private var inNestedString = false

  /// The first bytes of a token, up to a fixed limit. Past it, the token counts as too long, and
  /// only whether every byte is a digit is still tracked.
  private struct Capture {
    let limit: Int
    var bytes: [UInt8] = []
    var tooLong = false
    var allDigits = true

    mutating func reset() {
      bytes = []
      tooLong = false
      allDigits = true
    }

    mutating func append(_ byte: UInt8) {
      if !(UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) { allDigits = false }

      guard !tooLong else { return }

      guard bytes.count < limit else {
        tooLong = true
        return
      }

      bytes.append(byte)
    }
  }

  private var key = Capture(limit: keyCapture)
  private var current = Key.other
  private var value = Capture(limit: valueCapture)

  private var versions = 0
  private var lists = 0
  private var version: Int?
  private var failure: String?

  /// Scans the next bytes of the file. False once the scan has decided, so no more need reading.
  mutating func feed(_ bytes: [UInt8]) -> Bool {
    for byte in bytes {
      step(byte)

      if failure != nil { return false }
    }

    return true
  }

  /// The judgment once the file has ended.
  func finish() -> HSTSFile.Reading {
    if let failure { return .setAside(failure) }

    guard state == .afterObject else { return .setAside("it is not a JSON object (it ends early)") }

    guard versions > 0 else { return .setAside("it has no version") }

    // A version that is not newer already failed the scan, so one is newer here.
    guard let version else { return .setAside("its version is not a whole number above 0") }

    return .newer(version)
  }

  private static func isSpace(_ byte: UInt8) -> Bool {
    byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
  }

  /// A byte that cannot sit inside a number or a literal, and cannot end one either.
  private static func breaksScalar(_ byte: UInt8) -> Bool {
    switch byte {
    case UInt8(ascii: "\""), UInt8(ascii: "{"), UInt8(ascii: "["), UInt8(ascii: "]"),
      UInt8(ascii: ":"):
      true
    default:
      false
    }
  }

  private mutating func fail(_ reason: String) {
    failure = reason
  }

  private mutating func step(_ byte: UInt8) {
    switch state {
    case .start:
      if Self.isSpace(byte) { return }

      if byte == UInt8(ascii: "{") { state = .keyOrEnd } else { fail("it is not a JSON object") }

    case .keyOrEnd, .key:
      if Self.isSpace(byte) { return }

      if byte == UInt8(ascii: "\"") {
        beginKey()
      } else if byte == UInt8(ascii: "}") && state == .keyOrEnd {
        state = .afterObject
      } else {
        fail("it is not a JSON object (an object key must be a string)")
      }

    case .inKey:
      key.append(byte)

      if escaped {
        escaped = false
      } else if byte == UInt8(ascii: "\\") {
        escaped = true
      } else if byte == UInt8(ascii: "\"") {
        endKey()
      }

    case .afterKey:
      if Self.isSpace(byte) { return }

      if byte == UInt8(ascii: ":") {
        state = .beforeValue
      } else {
        fail("it is not a JSON object (a colon must follow a key)")
      }

    case .beforeValue:
      beginValue(byte)

    case .inString:
      if escaped {
        escaped = false
      } else if byte == UInt8(ascii: "\\") {
        escaped = true
      } else if byte == UInt8(ascii: "\"") {
        endValue(scalar: false)
      }

    case .inScalar:
      if Self.isSpace(byte) || byte == UInt8(ascii: ",") || byte == UInt8(ascii: "}") {
        endValue(scalar: true)

        if failure == nil { step(byte) }
      } else if Self.breaksScalar(byte) {
        fail("it is not a JSON object (a value does not end)")
      } else if current == .version {
        value.append(byte)
      }

    case .inNested:
      stepNested(byte)

    case .afterValue:
      if Self.isSpace(byte) { return }

      if byte == UInt8(ascii: ",") {
        state = .key
      } else if byte == UInt8(ascii: "}") {
        state = .afterObject
      } else {
        fail("it is not a JSON object (a comma or } is missing)")
      }

    case .afterObject:
      if !Self.isSpace(byte) { fail("it is not a JSON object (something follows it)") }
    }
  }

  private mutating func stepNested(_ byte: UInt8) {
    if inNestedString {
      if escaped {
        escaped = false
      } else if byte == UInt8(ascii: "\\") {
        escaped = true
      } else if byte == UInt8(ascii: "\"") {
        inNestedString = false
      }

      return
    }

    switch byte {
    case UInt8(ascii: "\""):
      inNestedString = true

    case UInt8(ascii: "{"), UInt8(ascii: "["):
      depth += 1

    case UInt8(ascii: "}"), UInt8(ascii: "]"):
      depth -= 1

      if depth == 0 { endValue(scalar: false) }

    default:
      break
    }
  }

  private mutating func beginKey() {
    key.reset()
    key.append(UInt8(ascii: "\""))
    escaped = false
    state = .inKey
  }

  private mutating func endKey() {
    state = .afterKey
    current = .other

    guard !key.tooLong else { return }

    guard let text = HSTSFile.string(key.bytes[...]) else {
      return fail("a key cannot be read")
    }

    switch text {
    case "version":
      current = .version
      versions += 1

      if versions > 1 { fail("it names version twice") }

    case "list":
      current = .list
      lists += 1

      if lists > 1 { fail("it names list twice") }

    default:
      break
    }
  }

  private mutating func beginValue(_ byte: UInt8) {
    if Self.isSpace(byte) { return }

    value.reset()
    escaped = false

    switch byte {
    case UInt8(ascii: "\""):
      state = .inString

    case UInt8(ascii: "{"), UInt8(ascii: "["):
      depth = 1
      inNestedString = false
      state = .inNested

    case UInt8(ascii: ","), UInt8(ascii: "}"), UInt8(ascii: "]"), UInt8(ascii: ":"):
      fail("it is not a JSON object (a value is missing)")

    default:
      state = .inScalar

      if current == .version { value.append(byte) }
    }
  }

  /// Ends a top-level value. A `version` that is not a newer whole number decides the file, so
  /// the scan stops there.
  private mutating func endValue(scalar: Bool) {
    state = .afterValue

    guard current == .version else { return }

    // Digits too many to keep name a number past `Int`, which `wholeNumber` reads as `Int.max`.
    let number =
      value.tooLong
      ? (value.allDigits && value.bytes.first != UInt8(ascii: "0") ? Int.max : nil)
      : HSTSFile.wholeNumber(value.bytes[...])

    guard scalar, let number else {
      return fail("its version is not a whole number above 0")
    }

    guard number > HSTSFile.currentVersion else {
      return fail("it is over \(HSTSFile.maxBytes) bytes")
    }

    version = number
  }
}
