import ScriptWire

/// The handle a script holds for a form it opened. It is a string, which the script passes back and
/// never reads.
public enum FormHandle {
  public static func text(_ serial: UInt64) -> String {
    "h\(serial)"
  }

  /// The longest handle a form can have, which the result budget measures. The wire's cap on a handle
  /// is larger, and measuring that would refuse forms whose answers fit.
  static let longest = text(ScriptProtocol.maxID)
}
