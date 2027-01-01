import AppKit
import TextViewerModel
import Theme

/// The viewer's one find bar: the query, a line about the matches, and next, previous, and close.
///
/// They share one line while the bar has room for the field and the longest count. In a narrower bar
/// the count and the buttons move to a second line under the field, and a count too long for that line
/// is cut at its tail. Only the constraints change between the shapes, so the field keeps the
/// keyboard while a pane is resized.
///
/// The field keeps its query in the pane. It has no autosave name for its recents and nothing here
/// touches the system find pasteboard.
@MainActor
final class FindBarView: NSView, NSSearchFieldDelegate {
  let field = NSSearchField()
  let countLabel = NSTextField(labelWithString: "")
  private let previousButton = NSButton()
  private let nextButton = NSButton()
  private let closeButton = NSButton(title: "Done", target: nil, action: nil)
  private var oneLine: [NSLayoutConstraint] = []
  private var twoLines: [NSLayoutConstraint] = []
  private var fieldBeforeCount: [NSLayoutConstraint] = []
  private var fieldBeforeButtons: [NSLayoutConstraint] = []
  private var reservedEdges: [NSLayoutConstraint] = []
  private var longestCountWidth: CGFloat = 0
  private var isOnTwoLines = false

  /// How far the top line stays in from the bar's right edge, beyond the usual margin. The pane sets
  /// it while the host's badge covers the corner, which is above a second line.
  var trailingReserve: CGFloat = 0 {
    didSet {
      for edge in reservedEdges { edge.constant = -(Self.margin + trailingReserve) }
      fit()
    }
  }

  private static let margin: CGFloat = 10
  private static let gap: CGFloat = 8
  private static let lineGap: CGFloat = 4
  private static let twoLineInset: CGFloat = 6
  private static let oneLineHeight: CGFloat = 28

  /// The least the field may be on a shared line.
  private static let sharedFieldWidth: CGFloat = 160

  /// The query changed, whether by typing or by the pane setting it.
  var onQuery: ((String) -> Void)?

  /// Return or a button asks for the next match, Shift-Return or a button for the previous.
  var onStep: ((Bool) -> Void)?

  /// Escape or Done closes the bar.
  var onClose: (() -> Void)?

  init() {
    super.init(frame: .zero)

    setAccessibilityIdentifier("text-viewer-find-bar")

    field.placeholderString = "Find in document"
    field.sendsWholeSearchString = false
    field.sendsSearchStringImmediately = true
    field.target = self
    field.action = #selector(queryChanged)
    field.delegate = self
    field.setAccessibilityIdentifier("text-viewer-find")

    countLabel.font = .systemFont(ofSize: 11)
    countLabel.alignment = .right
    countLabel.setContentHuggingPriority(.required, for: .horizontal)
    countLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    countLabel.lineBreakMode = .byTruncatingTail
    countLabel.setAccessibilityIdentifier("text-viewer-find-count")

    configure(previousButton, symbol: "chevron.up", label: "Previous match", id: "previous")
    configure(nextButton, symbol: "chevron.down", label: "Next match", id: "next")
    previousButton.action = #selector(previousPressed)
    nextButton.action = #selector(nextPressed)

    closeButton.bezelStyle = .rounded
    closeButton.controlSize = .small
    closeButton.target = self
    closeButton.action = #selector(closePressed)
    closeButton.setAccessibilityIdentifier("text-viewer-find-close")

    for view in [field, countLabel, previousButton, nextButton, closeButton] {
      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view)
    }

    longestCountWidth = measureLongestCount()
    constrain()

    isHidden = true
    update(FindState())
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  private func configure(_ button: NSButton, symbol: String, label: String, id: String) {
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    button.bezelStyle = .texturedRounded
    button.isBordered = true
    button.controlSize = .small
    button.target = self
    button.setAccessibilityLabel(label)
    button.setAccessibilityIdentifier("text-viewer-find-\(id)")
  }

  /// The width of the longest line any engine can make the bar show, in the user's own number
  /// format.
  private func measureLongestCount() -> CGFloat {
    var state = FindState()
    state.query = " "
    state.matchCount = FindMatching.maxMatches
    state.current = FindMatching.maxMatches - 1
    state.capped = true

    let label = NSTextField(labelWithString: state.status)
    label.font = countLabel.font

    return label.intrinsicContentSize.width
  }

  private func constrain() {
    // The outer edges yield before the pane's first layout, when the bar has no size, and while a
    // narrower bar waits for its other shape. Below the width of the buttons they yield for good.
    func yielding(_ constraint: NSLayoutConstraint) -> NSLayoutConstraint {
      constraint.priority = .init(999)
      return constraint
    }

    let reserved = -(Self.margin + trailingReserve)
    let buttonsEdge = yielding(
      closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: reserved))
    let fieldEdge = yielding(
      field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: reserved))
    reservedEdges = [buttonsEdge, fieldEdge]

    NSLayoutConstraint.activate([
      yielding(field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.margin)),
      countLabel.trailingAnchor.constraint(
        equalTo: previousButton.leadingAnchor, constant: -Self.gap),
      previousButton.trailingAnchor.constraint(
        equalTo: nextButton.leadingAnchor, constant: -Self.gap),
      nextButton.trailingAnchor.constraint(
        equalTo: closeButton.leadingAnchor, constant: -Self.gap),
      countLabel.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
      previousButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
      nextButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
    ])

    oneLine = [
      buttonsEdge,
      yielding(heightAnchor.constraint(equalToConstant: Self.oneLineHeight)),
      field.centerYAnchor.constraint(equalTo: centerYAnchor),
      closeButton.centerYAnchor.constraint(equalTo: field.centerYAnchor),
      yielding(field.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.sharedFieldWidth)),
    ]
    twoLines = [
      fieldEdge,
      yielding(
        closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.margin)),
      yielding(
        countLabel.leadingAnchor.constraint(
          greaterThanOrEqualTo: leadingAnchor, constant: Self.margin)),
      field.topAnchor.constraint(equalTo: topAnchor, constant: Self.twoLineInset),
      closeButton.topAnchor.constraint(equalTo: field.bottomAnchor, constant: Self.lineGap),
      yielding(
        bottomAnchor.constraint(equalTo: closeButton.bottomAnchor, constant: Self.twoLineInset)),
    ]
    fieldBeforeCount = [
      field.trailingAnchor.constraint(equalTo: countLabel.leadingAnchor, constant: -Self.gap)
    ]
    fieldBeforeButtons = [
      field.trailingAnchor.constraint(equalTo: previousButton.leadingAnchor, constant: -Self.gap)
    ]
  }

  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    fit()
  }

  /// Asks for the other shape when the width calls for it. A size usually arrives in the middle of a
  /// layout pass, and a constraint changed there leaves the bar out of place. So the change waits
  /// for `updateConstraints`.
  private func fit() {
    if wantsTwoLines != isOnTwoLines { needsUpdateConstraints = true }
  }

  /// The bar's width alone decides, never the count shown now, so the buttons stay put as a search
  /// runs.
  private var wantsTwoLines: Bool {
    guard bounds.width > 0 else { return isOnTwoLines }

    let buttons = [previousButton, nextButton, closeButton]
      .reduce(0) { $0 + Self.gap + $1.intrinsicContentSize.width }
    let needed =
      Self.margin + Self.sharedFieldWidth + Self.gap + longestCountWidth + buttons + Self.margin
      + trailingReserve

    return bounds.width < needed
  }

  override func updateConstraints() {
    isOnTwoLines = wantsTwoLines

    let beside = countLabel.isHidden ? fieldBeforeButtons : fieldBeforeCount
    let wanted = isOnTwoLines ? twoLines : oneLine + beside
    let all = oneLine + twoLines + fieldBeforeCount + fieldBeforeButtons

    NSLayoutConstraint.deactivate(all.filter { !wanted.contains($0) })
    NSLayoutConstraint.activate(wanted)

    super.updateConstraints()
  }

  var query: String {
    get { field.stringValue }
    set { field.stringValue = newValue }
  }

  /// Opens the bar, puts the keyboard in the field, and selects the query so typing replaces it.
  func open() {
    isHidden = false
    window?.makeFirstResponder(field)
    field.selectText(nil)
  }

  /// Shows the bar without taking the keyboard, as Use Selection for Find does.
  func reveal() {
    isHidden = false
  }

  func close() {
    isHidden = true
    field.stringValue = ""
  }

  func update(_ state: FindState) {
    countLabel.stringValue = state.status
    countLabel.toolTip = state.status.isEmpty ? nil : state.status
    countLabel.isHidden = state.status.isEmpty
    needsUpdateConstraints = true
    previousButton.isEnabled = state.hasMatch
    nextButton.isEnabled = state.hasMatch
  }

  func apply(_ palette: ThemePalette) {
    countLabel.textColor = palette.secondaryText.nsColor
    appearance = NSAppearance(named: palette.flavor.isDark ? .darkAqua : .aqua)
  }

  @objc private func queryChanged() {
    onQuery?(field.stringValue)
  }

  @objc private func previousPressed() { onStep?(false) }

  @objc private func nextPressed() { onStep?(true) }

  @objc private func closePressed() { onClose?() }

  /// Return steps to the next match, Shift-Return to the previous one, and Escape closes the bar.
  /// Both return true so the field does not also send its own action.
  func control(
    _ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector
  ) -> Bool {
    guard control === field else { return false }

    switch commandSelector {
    case #selector(NSResponder.insertNewline(_:)):
      onStep?(NSApp.currentEvent?.modifierFlags.contains(.shift) != true)
      return true

    case #selector(NSResponder.cancelOperation(_:)):
      onClose?()
      return true

    default:
      return false
    }
  }
}
