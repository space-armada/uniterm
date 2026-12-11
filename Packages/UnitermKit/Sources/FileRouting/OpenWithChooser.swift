import AppKit
import AppletKit

/// How the user left the "Open With" chooser.
public enum OpenWithOutcome: Sendable, Equatable {
  /// Open the file in this applet type.
  case open(appletTypeID: String)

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

  /// The alert the chooser shows. The buttons are Open, Cancel, and, when anything is stored for
  /// the type, Clear Saved Choice.
  ///
  /// When the stored choice is one this build will not use, the informative text says so below the
  /// prompt. The alert wraps that text to its own width, which a fixed accessory frame would not.
  ///
  /// The line never says which build wrote the choice. A build cannot tell a newer build's value
  /// from a damaged one.
  public func makeAlert() -> NSAlert {
    let stored = model.storedChoice

    let alert = NSAlert()
    alert.messageText = "Open \u{201C}\(model.file.lastPathComponent)\u{201D} with"
    alert.informativeText = "Pick the applet that opens this file."

    if stored == .unused {
      alert.informativeText += "\n\n" + unusedChoiceLine
    }

    alert.addButton(withTitle: "Open")
    alert.addButton(withTitle: "Cancel")

    if stored != .none {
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

  /// Shows the chooser over `window`, or on its own when there is none, and returns what the user
  /// did. Choosing Open saves the pick when the checkbox is on.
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
      return .open(appletTypeID: model.confirm())

    case .alertThirdButtonReturn:
      model.clearSavedChoice()
      return .clearedSavedChoice

    default:
      return .cancelled
    }
  }
}
