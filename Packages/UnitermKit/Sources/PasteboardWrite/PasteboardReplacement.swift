import AppKit

/// What became of a write that replaced a pasteboard's contents.
public enum PasteboardWriteOutcome: Equatable, Sendable {
  case written

  /// The write failed because another program has written the pasteboard. Its content is there.
  case takenByAnotherProgram

  /// The write failed, and nothing shows another program at work.
  case failed
}

/// One replacement of what a pasteboard holds: a clear, then the new content.
///
/// AppKit answers a write with only a Bool, so the change count tells why one failed. The clear
/// moves the count by exactly one, and writing the content does not move it. After a failed write,
/// any count but `ownCount` means another program wrote.
///
/// The count that `clearContents` returns cannot serve here. A program that writes before that call
/// returns is already in it.
@MainActor
public struct PasteboardReplacement {
  /// The change count before the clear.
  public let countBefore: Int

  /// The change count the pasteboard holds when nothing but this replacement changed it.
  public var ownCount: Int { countBefore + 1 }

  private let pasteboard: NSPasteboard

  /// Reads the count, so make this right before `write`.
  public init(of pasteboard: NSPasteboard) {
    self.pasteboard = pasteboard
    countBefore = pasteboard.changeCount
  }

  /// Clears the pasteboard and runs `content`, which writes to it and returns AppKit's answer. A
  /// failed write restores nothing. A test replaces `clear` to stand in for another program.
  public func write(
    clear: (NSPasteboard) -> Void = { $0.clearContents() },
    content: (NSPasteboard) -> Bool
  ) -> PasteboardWriteOutcome {
    clear(pasteboard)

    if content(pasteboard) { return .written }

    return pasteboard.changeCount == ownCount ? .failed : .takenByAnotherProgram
  }
}
