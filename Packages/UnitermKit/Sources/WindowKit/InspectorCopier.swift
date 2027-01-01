import AppKit
import AppletKit
import Foundation
import PasteboardWrite

/// The Pane Inspector's Copy controls: the full raw value of a field onto a pasteboard.
///
/// The value may be large, such as a browser's undo part, so the text is made off the main thread.
/// Only the last Copy pressed writes. A Copy whose text is made after a later press, or after
/// anything else changed the pasteboard, writes nothing. A copy never overwrites what the user
/// copied after pressing it.
///
/// The last press is reported when it writes nothing: the value has no text, the pasteboard changed
/// under it, or its write failed. A press a later one replaced is not.
@MainActor
final class InspectorCopier {
  /// Makes the text to copy. It runs off the main actor. Nil means the value could not be written as
  /// JSON, such as one that holds a number that is not finite.
  typealias Render = @Sendable (InspectorField.Value) async -> String?

  /// The default render. It runs the encode on a background task.
  static let render: Render = { value in
    await Task.detached(priority: .userInitiated) { text(of: value) }.value
  }

  var textWriter = PasteboardTextWriter()

  private let pasteboard: NSPasteboard
  private let render: Render
  private let report: (String) -> Void
  private var latest = 0

  /// Presses that wrote, and presses that found themselves superseded or stale. Tests read them.
  private(set) var written = 0
  private(set) var dropped = 0

  /// `report` takes what to tell the user of a press that should have written and did not.
  init(
    pasteboard: NSPasteboard, render: @escaping Render = InspectorCopier.render,
    report: @escaping (String) -> Void = { _ in }
  ) {
    self.pasteboard = pasteboard
    self.render = render
    self.report = report
  }

  /// Copies a value. The pasteboard's change count is read at the press, and the write happens only
  /// if it still reads the same when the text is ready.
  @discardableResult
  func copy(_ value: InspectorField.Value) -> Task<Void, Never> {
    latest += 1

    let press = latest
    let changes = pasteboard.changeCount
    let render = render

    return Task { @MainActor [weak self] in
      let text = await render(value)

      guard let self else { return }

      guard press == latest else {
        dropped += 1
        return
      }

      guard pasteboard.changeCount == changes else {
        dropped += 1
        report("Nothing was copied. The clipboard changed while the value was being read.")
        return
      }

      guard let text else {
        dropped += 1
        report("The value could not be copied. It could not be written as JSON.")
        return
      }

      switch textWriter.replace(pasteboard, with: text) {
      case .written:
        written += 1
      case .takenByAnotherProgram:
        report("Nothing was copied. The clipboard changed while the value was being copied.")
      case .failed:
        report("The value could not be copied.")
      }
    }
  }

  /// The full raw value as text. A JSON value copies pretty-printed. Verbatim bytes copy as their
  /// UTF-8 text, or as the hex the panel shows when they are not UTF-8. Nothing is capped.
  nonisolated static func text(of value: InspectorField.Value) -> String? {
    switch value {
    case .text(let text), .note(let text): return text
    case .json(let json): return InspectorText.copyText(of: json)
    case .bytes(let data): return InspectorText.copyText(of: data)

    case .undo(let state):
      guard let json = try? state.json() else { return nil }

      return InspectorText.copyText(of: json)
    }
  }
}
