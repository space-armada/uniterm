import AppKit
import PasteboardWrite
import ScriptHost

/// The general pasteboard, as the typed clipboard requests of scripts and drivers reach it. Only
/// plain text crosses, in both directions.
///
/// A read can wait on the app that put the text there, so it runs off the main actor, as ADR-08
/// asks. A write hands the text to the pasteboard server and waits on no other app.
@MainActor
public final class PasteboardClipboard: ScriptClipboard {
  private let pasteboard: NSPasteboard

  var textWriter = PasteboardTextWriter()

  /// `pasteboard` is the general one in the app. A test passes a private one.
  public init(pasteboard: NSPasteboard = .general) {
    self.pasteboard = pasteboard
  }

  public func readText() async -> String? {
    let name = pasteboard.name

    return await Task.detached { NSPasteboard(name: name).string(forType: .string) }.value
  }

  public func writeText(_ text: String) -> PasteboardWriteOutcome {
    textWriter.replace(pasteboard, with: text)
  }
}
