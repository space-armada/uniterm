import Darwin

/// The environment a terminal's child starts from, held as the exact bytes of each variable.
///
/// Foundation's view of the environment turns each byte that is not valid UTF-8 into U+FFFD. A
/// base read from libc's `environ` keeps every byte, so a shell sees what the process had.
public struct BaseEnvironment: Sendable, Equatable {
  /// Each variable's value by its name, both as bytes.
  public private(set) var variables: [[UInt8]: [UInt8]]

  public init(_ variables: [String: String]) {
    self.variables = Dictionary(
      uniqueKeysWithValues: variables.map { (Array($0.key.utf8), Array($0.value.utf8)) })
  }

  private init(bytes: [[UInt8]: [UInt8]]) {
    variables = bytes
  }

  /// This process's environment as it is now. An entry with no `=`, or with an empty name, is
  /// skipped. When a name appears twice the first entry wins, as `getenv` reads it.
  ///
  /// Read it where no other thread can change the environment, such as at the start of `main`.
  public static func ofThisProcess() -> BaseEnvironment {
    var entries: [[UInt8]] = []
    var cursor = environ

    while let pointer = cursor.pointee {
      entries.append(
        UnsafeBufferPointer(start: pointer, count: strlen(pointer)).map { UInt8(bitPattern: $0) })
      cursor += 1
    }

    return decoding(entries: entries)
  }

  /// The base that `NAME=value` entries make, read as `ofThisProcess` reads `environ`.
  static func decoding(entries: [[UInt8]]) -> BaseEnvironment {
    var variables: [[UInt8]: [UInt8]] = [:]

    for entry in entries {
      guard let equals = entry.firstIndex(of: UInt8(ascii: "=")), equals > 0 else { continue }

      let name = Array(entry[..<equals])
      if variables[name] == nil {
        variables[name] = Array(entry[(equals + 1)...])
      }
    }

    return BaseEnvironment(bytes: variables)
  }

  /// A variable's value as text, with each byte that is not valid UTF-8 read as U+FFFD. Setting
  /// nil removes the variable.
  public subscript(name: String) -> String? {
    get { variables[Array(name.utf8)].map { String(decoding: $0, as: UTF8.self) } }
    set { variables[Array(name.utf8)] = newValue.map { Array($0.utf8) } }
  }

  /// Every variable as text, with each byte that is not valid UTF-8 read as U+FFFD.
  public var strings: [String: String] {
    Dictionary(
      variables.map {
        (String(decoding: $0.key, as: UTF8.self), String(decoding: $0.value, as: UTF8.self))
      }, uniquingKeysWith: { first, _ in first })
  }

  /// The variables whose names `isKept` accepts. A name that is not valid UTF-8 is read with
  /// U+FFFD in place of each bad byte.
  public func filter(_ isKept: (String) -> Bool) -> BaseEnvironment {
    BaseEnvironment(bytes: variables.filter { isKept(String(decoding: $0.key, as: UTF8.self)) })
  }
}
