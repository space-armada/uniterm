import AppKit

/// Replaces a pasteboard's contents with plain text and says what became of the write.
///
/// Each place that copies text holds one, and a test replaces its parts to stand in for a failed
/// write or for another program.
@MainActor
public struct PasteboardTextWriter {
  public var clear: (NSPasteboard) -> Void = { $0.clearContents() }
  public var setString: (String, NSPasteboard) -> Bool = { $1.setString($0, forType: .string) }

  public init() {}

  public func replace(
    _ pasteboard: NSPasteboard, with text: String
  ) -> PasteboardWriteOutcome {
    PasteboardReplacement(of: pasteboard).write(clear: clear) { setString(text, $0) }
  }
}
