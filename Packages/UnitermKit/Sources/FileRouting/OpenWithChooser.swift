import AppKit
import AppletKit

/// What became of the request to save the pick for the file's exact type.
public enum OpenWithSave: Sendable, Equatable {
  /// The user did not ask, or the type is dynamic and takes no saved choice.
  case notRequested

  case saved

  /// The user asked, and the store wrote nothing. The whole stored value is one this build cannot
  /// read. It can become so after the chooser opened, when another process writes the value.
  case wroteNothing
}

/// How the user left the "Open With" chooser.
public enum OpenWithOutcome: Sendable, Equatable {
  /// Open the file in this applet type.
  case open(appletTypeID: String, save: OpenWithSave)

  /// The user cleared the saved choice. The caller routes the file again by rank.
  case clearedSavedChoice

  case cancelled
}

/// The "Open With" chooser: a sheet or a panel that lists every applet that declares the file's
/// type, offers to remember the pick for the exact type, and clears a remembered pick.
@MainActor
public final class OpenWithChooser: NSObject {
  private let model: OpenWithModel
  private let popUp = NSPopUpButton(frame: .zero, pullsDown: false)
  private let checkbox: NSButton

  public init(model: OpenWithModel) {
    self.model = model

    checkbox = NSButton(
      checkboxWithTitle: "Always use this for \(model.type) files", target: nil, action: nil)

    super.init()

    for candidate in model.candidates {
      popUp.addItem(withTitle: candidate.displayName)
      popUp.lastItem?.representedObject = candidate.typeID
    }

    if let index = model.candidates.firstIndex(where: { $0.typeID == model.selection }) {
      popUp.selectItem(at: index)
    }

    checkbox.state = model.alwaysUse ? .on : .off
    checkbox.isEnabled = model.canSaveChoice
  }

  /// The alert the chooser shows. The buttons are Open, Cancel, and, when an entry is stored for
  /// the type, Clear Saved Choice.
  ///
  /// When the stored choice is one this build will not use, the informative text says so below the
  /// prompt. The alert wraps that text to its own width, which a fixed accessory frame would not.
  ///
  /// When the whole stored value cannot be read, no entry can be, so there is no Clear and no
  /// per-type line. The checkbox is off and disabled, and a line says why.
  ///
  /// Neither line says which build wrote the value. A build cannot tell a newer build's value from
  /// a damaged one.
  public func makeAlert() -> NSAlert {
    let stored = model.storedChoice

    if stored == .wholeValueUnreadable {
      checkbox.state = .off
      checkbox.isEnabled = false
    }

    let alert = NSAlert()
    alert.messageText = "Open \u{201C}\(model.file.lastPathComponent)\u{201D} with"
    alert.informativeText = "Pick the applet that opens this file."

    switch stored {
    case .unused: alert.informativeText += "\n\n" + unusedChoiceLine
    case .wholeValueUnreadable: alert.informativeText += "\n\n" + Self.unreadableWholeValueLine
    case .none, .used: break
    }

    alert.addButton(withTitle: "Open")
    alert.addButton(withTitle: "Cancel")

    if stored == .used || stored == .unused {
      alert.addButton(withTitle: "Clear Saved Choice")
    }

    let stack = NSStackView(views: [popUp, checkbox])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    stack.frame = NSRect(x: 0, y: 0, width: 280, height: 56)

    alert.accessoryView = stack
    return alert
  }

  /// Says that a choice is stored and unused here, that it is kept, and what removes it. A dynamic
  /// type cannot take a saved choice, so only clearing removes one stored for it.
  private var unusedChoiceLine: String {
    let removal =
      model.canSaveChoice
      ? "Clearing it or saving a new choice removes it for every version of uniterm."
      : "Clearing it removes it for every version of uniterm."

    return "A choice is saved for this file type. This version of uniterm does not use it. "
      + "It is kept as it is until you change it. " + removal
  }

  /// Says the whole stored value cannot be read, that it is kept, and that nothing can be saved.
  /// It names no way to remove the value. No uniterm build writes one, and the way out is a
  /// destructive step outside uniterm.
  static let unreadableWholeValueLine =
    "This version of uniterm cannot read what is stored for saved Open With choices. "
    + "It is kept as it is. No choice can be saved while it is there."

  /// Shows the chooser over `window`, or on its own when there is none, and returns what the user
  /// did. Choosing Open asks to save the pick when the checkbox is on, and the outcome says whether
  /// the save wrote anything.
  public func present(in window: NSWindow?) async -> OpenWithOutcome {
    let alert = makeAlert()

    let response: NSApplication.ModalResponse
    if let window {
      response = await alert.beginSheetModal(for: window)
    } else {
      response = alert.runModal()
    }

    return settle(response)
  }

  func settle(_ response: NSApplication.ModalResponse) -> OpenWithOutcome {
    switch response {
    case .alertFirstButtonReturn:
      if let id = popUp.selectedItem?.representedObject as? String {
        model.selection = id
      }

      model.alwaysUse = checkbox.state == .on
      return model.confirm()

    case .alertThirdButtonReturn:
      model.clearSavedChoice()
      return .clearedSavedChoice

    default:
      return .cancelled
    }
  }
}
