import AppKit
import LayoutKit

/// A window of the saved layout that this build cannot read, held as its exact bytes.
///
/// It holds no panes, so nothing can split it, pop a pane out of it, move a pane into it, or reach
/// it from a program. It is not a main window, and the window set lists it apart from those. It says
/// what it keeps, and the only thing the user can do is close it. Closing it discards the kept
/// window, as closing any window discards its panes, so it says that too.
///
/// While it stays open, every save writes its bytes back in its place in the windows list.
@MainActor
public final class KeptWindowController: NSWindowController, NSWindowDelegate {
  /// The bytes the layout file held for the window.
  public let kept: KeptNode

  /// Runs once the window has closed.
  var onClose: ((KeptWindowController) -> Void)?

  init(keeping kept: KeptNode, identifier: String) {
    self.kept = kept

    let size = NSSize(width: 460, height: 220)
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable],
      backing: .buffered, defer: false)
    window.title = "Unread window"
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.setAccessibilityIdentifier(identifier)
    window.contentView = KeptWindowView(bytes: kept.bytes.count)
    window.center()

    super.init(window: window)

    window.delegate = self

    (window.contentView as? KeptWindowView)?.onClose = { [weak window] in
      window?.performClose(nil)
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  public func windowWillClose(_ notification: Notification) {
    onClose?(self)
  }
}

@MainActor
private final class KeptWindowView: NSView {
  var onClose: (() -> Void)?

  init(bytes: Int) {
    super.init(frame: .zero)

    let noun = bytes == 1 ? "byte" : "bytes"

    let heading = NSTextField(wrappingLabelWithString: "This window could not be read")
    heading.font = .systemFont(ofSize: 13, weight: .semibold)
    heading.alignment = .center
    heading.isSelectable = false

    let reason = NSTextField(
      wrappingLabelWithString:
        "This version of uniterm cannot read this saved window. Its \(bytes) saved \(noun) are kept as they were and saved again unchanged."
    )
    reason.font = .systemFont(ofSize: 12)
    reason.alignment = .center
    reason.textColor = .secondaryLabelColor

    let warning = NSTextField(
      wrappingLabelWithString:
        "Closing this window discards it. Nothing can reopen it.")
    warning.font = .systemFont(ofSize: 12)
    warning.alignment = .center
    warning.isSelectable = false
    warning.setAccessibilityIdentifier("kept-window-warning")

    let close = NSButton(title: "Close Window", target: nil, action: nil)
    close.target = self
    close.action = #selector(closeClicked)
    close.setAccessibilityIdentifier("kept-window-close")

    let stack = NSStackView(views: [heading, reason, warning, close])
    stack.orientation = .vertical
    stack.alignment = .centerX
    stack.spacing = 6
    stack.setCustomSpacing(14, after: warning)
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)

    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: centerYAnchor),
      stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 20),
      stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),
    ])

    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityIdentifier("kept-window")
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  @objc private func closeClicked() {
    onClose?()
  }
}
