import AppKit
import Theme

/// A window's banner above its panes, for files that take long to open, files that could not be
/// checked, and files ready to be asked about, and the same three for downloads to show in Finder.
/// It never takes the keyboard focus by itself, and its buttons take it like any other button.
///
/// The window gives it space of its own, so it hides no prompt, tab bar, or pane's banner.
@MainActor
final class OpenWaitBanner: NSView {
  private final class Row: NSStackView {
    let icon = NSImageView()
    let label = NSTextField(wrappingLabelWithString: "")
  }

  private let waitingRow = Row()
  private let uncheckedRow = Row()
  private let readyRow = Row()
  private let chooseButton = NSButton(title: "", target: nil, action: nil)
  private let readyDismissButton = NSButton(title: "", target: nil, action: nil)
  private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
  private let retryButton = NSButton(title: "Try Again", target: nil, action: nil)
  private let dismissButton = NSButton(title: "", target: nil, action: nil)
  private let revealingRow = Row()
  private let unrevealedRow = Row()
  private let foundRow = Row()
  private let revealCancelButton = NSButton(title: "Cancel", target: nil, action: nil)
  private let revealRetryButton = NSButton(title: "Try Again", target: nil, action: nil)
  private let revealDismissButton = NSButton(title: "", target: nil, action: nil)
  private let showButton = NSButton(title: "Show in Finder", target: nil, action: nil)
  private let foundDismissButton = NSButton(title: "", target: nil, action: nil)
  private let rows = NSStackView()
  private weak var waits: OpenWaits?
  private var shownWaiting = 0
  private var shownUnchecked = 0
  private var shownReady = 0
  private var shownRevealing = 0
  private var shownUnrevealed = 0
  private var shownFound = 0

  private var allRows: [Row] {
    [waitingRow, uncheckedRow, readyRow, revealingRow, unrevealedRow, foundRow]
  }

  /// Asks VoiceOver to read the banner as it appears. A test reads what would be said.
  var postAnnouncement: (Any, String) -> Void = { element, text in
    NSAccessibility.post(
      element: element, notification: .announcementRequested,
      userInfo: [
        .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
      ])
  }

  init() {
    super.init(frame: .zero)

    wantsLayer = true
    isHidden = true

    cancelButton.target = self
    cancelButton.action = #selector(cancel)
    cancelButton.setAccessibilityIdentifier("open-wait-cancel")
    retryButton.target = self
    retryButton.action = #selector(retry)
    retryButton.setAccessibilityIdentifier("open-wait-retry")
    dress(dismissButton, action: #selector(dismiss), identifier: "open-wait-dismiss")
    dress(
      readyDismissButton, action: #selector(dismissReady), identifier: "open-wait-ready-dismiss")
    chooseButton.target = self
    chooseButton.action = #selector(choose)
    chooseButton.setAccessibilityIdentifier("open-wait-choose")

    revealCancelButton.target = self
    revealCancelButton.action = #selector(cancelReveals)
    revealCancelButton.setAccessibilityIdentifier("reveal-wait-cancel")
    revealRetryButton.target = self
    revealRetryButton.action = #selector(retryReveals)
    revealRetryButton.setAccessibilityIdentifier("reveal-wait-retry")
    dress(
      revealDismissButton, action: #selector(dismissUnrevealed),
      identifier: "reveal-wait-dismiss")
    showButton.target = self
    showButton.action = #selector(showInFinder)
    showButton.setAccessibilityIdentifier("reveal-wait-show")
    dress(
      foundDismissButton, action: #selector(dismissFound),
      identifier: "reveal-wait-show-dismiss")

    fill(waitingRow, symbol: "hourglass", buttons: [cancelButton])
    fill(uncheckedRow, symbol: "exclamationmark.triangle", buttons: [retryButton, dismissButton])
    fill(readyRow, symbol: "doc", buttons: [chooseButton, readyDismissButton])

    rows.orientation = .vertical
    rows.alignment = .leading
    rows.spacing = 6
    fill(revealingRow, symbol: "hourglass", buttons: [revealCancelButton])
    fill(
      unrevealedRow, symbol: "exclamationmark.triangle",
      buttons: [revealRetryButton, revealDismissButton])
    fill(foundRow, symbol: "doc", buttons: [showButton, foundDismissButton])

    for row in allRows { rows.addArrangedSubview(row) }
    rows.translatesAutoresizingMaskIntoConstraints = false
    addSubview(rows)

    NSLayoutConstraint.activate([
      rows.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      rows.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
      rows.topAnchor.constraint(equalTo: topAnchor, constant: 6),
      rows.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
    ])
    NSLayoutConstraint.activate(
      allRows.map { $0.widthAnchor.constraint(equalTo: rows.widthAnchor) })

    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityIdentifier("open-wait-banner")
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  private func dress(_ button: NSButton, action: Selector, identifier: String) {
    button.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Dismiss")
    button.isBordered = false
    button.toolTip = "Dismiss"
    button.target = self
    button.action = action
    button.setAccessibilityIdentifier(identifier)
  }

  private func fill(_ row: Row, symbol: String, buttons: [NSButton]) {
    row.orientation = .horizontal
    row.alignment = .centerY
    row.distribution = .fill
    row.spacing = 8
    row.icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    row.icon.setAccessibilityElement(false)
    row.icon.setContentHuggingPriority(.required, for: .horizontal)
    row.label.setContentHuggingPriority(.defaultLow, for: .horizontal)
    row.label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    row.addArrangedSubview(row.icon)
    row.addArrangedSubview(row.label)

    for button in buttons {
      button.setContentCompressionResistancePriority(.required, for: .horizontal)
      row.addArrangedSubview(button)
    }
  }

  func apply(_ palette: ThemePalette) {
    layer?.backgroundColor = palette[.surface0].cgColor

    for row in allRows {
      row.icon.contentTintColor = palette[.yellow].nsColor
      row.label.textColor = palette[.text].nsColor
    }

    dismissButton.contentTintColor = palette[.subtext1].nsColor
    readyDismissButton.contentTintColor = palette[.subtext1].nsColor
    revealDismissButton.contentTintColor = palette[.subtext1].nsColor
    foundDismissButton.contentTintColor = palette[.subtext1].nsColor
  }

  /// Brings the banner up to date. A file that joins is announced, and one that leaves is not.
  func show(_ waits: OpenWaits) {
    self.waits = waits

    let waiting = waits.waitingText
    let unchecked = waits.uncheckedText
    let ready = waits.readyText
    let revealing = waits.revealingText
    let unrevealed = waits.unrevealedText
    let found = waits.foundText
    let texts = [waiting, unchecked, ready, revealing, unrevealed, found]

    for (row, text) in zip(allRows, texts) {
      row.isHidden = text == nil
      row.label.stringValue = text ?? ""
    }

    chooseButton.title = waits.readyButton ?? ""
    isHidden = waits.isEmpty
    setAccessibilityLabel(Self.label(for: waits))
    setAccessibilityValue(texts.compactMap { $0 }.joined(separator: " "))

    let joined = [
      waits.waiting.count > shownWaiting ? waiting : nil,
      waits.unchecked.count > shownUnchecked ? unchecked : nil,
      waits.ready.count > shownReady ? ready : nil,
      waits.shownRevealing.count > shownRevealing ? revealing : nil,
      waits.unrevealed.count > shownUnrevealed ? unrevealed : nil,
      waits.found.count > shownFound ? found : nil,
    ].compactMap { $0 }

    shownWaiting = waits.waiting.count
    shownUnchecked = waits.unchecked.count
    shownReady = waits.ready.count
    shownRevealing = waits.shownRevealing.count
    shownUnrevealed = waits.unrevealed.count
    shownFound = waits.found.count

    // The app is reachable from any Space, so VoiceOver hears it wherever the window sits.
    if !joined.isEmpty { postAnnouncement(NSApp as Any, joined.joined(separator: " ")) }
  }

  /// What VoiceOver calls the banner. A failure comes first, then the opens, then the downloads.
  private static func label(for waits: OpenWaits) -> String {
    if !waits.unchecked.isEmpty { return "File could not be checked" }
    if !waits.unrevealed.isEmpty { return "Download could not be checked" }
    if !waits.waiting.isEmpty || !waits.ready.isEmpty { return "Opening files" }

    return "Showing a download in Finder"
  }

  @objc private func cancelReveals() {
    waits?.cancelReveals()
  }

  @objc private func retryReveals() {
    waits?.retryReveals()
  }

  @objc private func dismissUnrevealed() {
    waits?.dismissUnrevealed()
  }

  @objc private func showInFinder() {
    waits?.showFirstFound()
  }

  @objc private func dismissFound() {
    waits?.dismissFound()
  }

  @objc private func cancel() {
    waits?.cancelAll()
  }

  @objc private func retry() {
    waits?.retryAll()
  }

  @objc private func dismiss() {
    waits?.dismissUnchecked()
  }

  @objc private func choose() {
    waits?.chooseFirst()
  }

  @objc private func dismissReady() {
    waits?.dismissReady()
  }
}
