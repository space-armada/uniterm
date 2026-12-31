import AppKit

/// The one find bar: the query, a line about the matches, and next, previous, and Done. A viewer can
/// give it a caption before the field and a tint behind it.
///
/// A viewer that names the longest count gets two shapes. The controls share one line while the bar
/// has room for the field and that count. In a narrower bar the count and the buttons move to a
/// second line under the field, and a count too long for that line is cut at its tail. Only the
/// constraints change between the shapes, so the field keeps the keyboard while a pane is resized.
///
/// The field keeps its query in the pane. It has no autosave name for its recents and nothing here
/// touches the system find pasteboard.
@MainActor
public final class FindBar: NSView, NSSearchFieldDelegate {
  /// The names the UI tests find the bar and its controls by.
  public struct Identifiers {
    let bar: String
    let field: String
    let count: String
    let previous: String
    let next: String
    let done: String

    public init(
      bar: String, field: String, count: String, previous: String, next: String, done: String
    ) {
      self.bar = bar
      self.field = field
      self.count = count
      self.previous = previous
      self.next = next
      self.done = done
    }
  }

  /// The room around and between the controls, and the height of a bar that has one line.
  public struct Metrics {
    let leading: CGFloat
    let trailing: CGFloat
    let gap: CGFloat
    let height: CGFloat

    public init(leading: CGFloat, trailing: CGFloat, gap: CGFloat, height: CGFloat) {
      self.leading = leading
      self.trailing = trailing
      self.gap = gap
      self.height = height
    }
  }

  /// The colors of a bar that stands apart from what is around it.
  public struct Tint {
    let background: NSColor
    let border: NSColor
    let caption: NSColor
    let count: NSColor

    public init(background: NSColor, border: NSColor, caption: NSColor, count: NSColor) {
      self.background = background
      self.border = border
      self.caption = caption
      self.count = count
    }
  }

  public let caption: NSTextField?
  public let field = NSSearchField()
  public let countLabel = NSTextField(labelWithString: "")
  public let previousButton = NSButton()
  public let nextButton = NSButton()
  public let doneButton = NSButton(title: "Done", target: nil, action: nil)

  private let metrics: Metrics
  private var oneLine: [NSLayoutConstraint] = []
  private var twoLines: [NSLayoutConstraint] = []
  private var fieldBeforeCount: [NSLayoutConstraint] = []
  private var fieldBeforeButtons: [NSLayoutConstraint] = []
  private var reservedEdges: [NSLayoutConstraint] = []
  private var longestCountWidth: CGFloat?
  private var isOnTwoLines = false

  /// How far the top line stays in from the bar's right edge, beyond the usual margin. A pane sets
  /// it while the host's badge covers the corner, which is above a second line.
  public var trailingReserve: CGFloat = 0 {
    didSet {
      for edge in reservedEdges { edge.constant = -(metrics.trailing + trailingReserve) }
      fit()
    }
  }

  private static let lineGap: CGFloat = 4
  private static let twoLineInset: CGFloat = 6

  /// The least the field may be on a shared line, in a bar that has a second line to give.
  private static let sharedFieldWidth: CGFloat = 160

  /// The query changed, whether by typing or by the viewer setting it.
  public var onQuery: ((String) -> Void)?

  /// Return or a button asks for the next match, Shift-Return or a button for the previous.
  public var onStep: ((Bool) -> Void)?

  /// Escape or Done closes the bar.
  public var onClose: (() -> Void)?

  /// `longestCount` is the longest line the viewer means to show whole beside the field, and a longer
  /// one may be cut. A viewer that passes none keeps one line at every width.
  public init(
    placeholder: String, identifiers: Identifiers, metrics: Metrics, caption: NSTextField? = nil,
    longestCount: String? = nil
  ) {
    self.metrics = metrics
    self.caption = caption

    super.init(frame: .zero)

    setAccessibilityIdentifier(identifiers.bar)

    field.placeholderString = placeholder
    field.sendsWholeSearchString = false
    field.sendsSearchStringImmediately = true
    field.target = self
    field.action = #selector(queryChanged)
    field.delegate = self
    field.setAccessibilityLabel(placeholder)
    field.setAccessibilityIdentifier(identifiers.field)

    countLabel.font = .systemFont(ofSize: 11)
    countLabel.alignment = .right
    countLabel.setContentHuggingPriority(.required, for: .horizontal)
    countLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    countLabel.lineBreakMode = .byTruncatingTail
    countLabel.setAccessibilityIdentifier(identifiers.count)

    configure(previousButton, symbol: "chevron.up", label: "Previous match")
    configure(nextButton, symbol: "chevron.down", label: "Next match")
    previousButton.action = #selector(previousPressed)
    previousButton.setAccessibilityIdentifier(identifiers.previous)
    nextButton.action = #selector(nextPressed)
    nextButton.setAccessibilityIdentifier(identifiers.next)

    doneButton.bezelStyle = .rounded
    doneButton.controlSize = .small
    doneButton.target = self
    doneButton.action = #selector(donePressed)
    doneButton.setAccessibilityLabel(doneButton.title)
    doneButton.setAccessibilityIdentifier(identifiers.done)

    for view in [caption, field, countLabel, previousButton, nextButton, doneButton] {
      guard let view else { continue }

      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view)
    }

    longestCountWidth = longestCount.map(width(ofCount:))
    constrain()

    isHidden = true
    update(status: "", hasMatch: false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  private func configure(_ button: NSButton, symbol: String, label: String) {
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    button.bezelStyle = .texturedRounded
    button.isBordered = true
    button.controlSize = .small
    button.target = self
    button.toolTip = label
    button.setAccessibilityLabel(label)
  }

  private func width(ofCount count: String) -> CGFloat {
    let label = NSTextField(labelWithString: count)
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

    let gap = metrics.gap
    let reserved = -(metrics.trailing + trailingReserve)
    let buttonsEdge = yielding(
      doneButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: reserved))
    let fieldEdge = yielding(
      field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: reserved))
    reservedEdges = [buttonsEdge, fieldEdge]

    if let caption {
      NSLayoutConstraint.activate([
        yielding(
          caption.leadingAnchor.constraint(equalTo: leadingAnchor, constant: metrics.leading)),
        field.leadingAnchor.constraint(equalTo: caption.trailingAnchor, constant: gap),
        caption.centerYAnchor.constraint(equalTo: field.centerYAnchor),
      ])
    } else {
      yielding(field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: metrics.leading))
        .isActive = true
    }

    NSLayoutConstraint.activate([
      countLabel.trailingAnchor.constraint(equalTo: previousButton.leadingAnchor, constant: -gap),
      previousButton.trailingAnchor.constraint(equalTo: nextButton.leadingAnchor, constant: -gap),
      nextButton.trailingAnchor.constraint(equalTo: doneButton.leadingAnchor, constant: -gap),
      countLabel.centerYAnchor.constraint(equalTo: doneButton.centerYAnchor),
      previousButton.centerYAnchor.constraint(equalTo: doneButton.centerYAnchor),
      nextButton.centerYAnchor.constraint(equalTo: doneButton.centerYAnchor),
    ])

    oneLine = [
      buttonsEdge,
      yielding(heightAnchor.constraint(equalToConstant: metrics.height)),
      field.centerYAnchor.constraint(equalTo: centerYAnchor),
      doneButton.centerYAnchor.constraint(equalTo: field.centerYAnchor),
    ]

    if longestCountWidth != nil {
      oneLine.append(
        yielding(field.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.sharedFieldWidth)))
    }

    twoLines = [
      fieldEdge,
      yielding(
        doneButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -metrics.trailing)),
      yielding(
        countLabel.leadingAnchor.constraint(
          greaterThanOrEqualTo: leadingAnchor, constant: metrics.leading)),
      field.topAnchor.constraint(equalTo: topAnchor, constant: Self.twoLineInset),
      doneButton.topAnchor.constraint(equalTo: field.bottomAnchor, constant: Self.lineGap),
      yielding(
        bottomAnchor.constraint(equalTo: doneButton.bottomAnchor, constant: Self.twoLineInset)),
    ]
    fieldBeforeCount = [
      field.trailingAnchor.constraint(equalTo: countLabel.leadingAnchor, constant: -gap)
    ]
    fieldBeforeButtons = [
      field.trailingAnchor.constraint(equalTo: previousButton.leadingAnchor, constant: -gap)
    ]
  }

  public override func setFrameSize(_ newSize: NSSize) {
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
    guard let longestCountWidth, bounds.width > 0 else { return isOnTwoLines }

    let gap = metrics.gap
    let lead = caption.map { $0.intrinsicContentSize.width + gap } ?? 0
    let buttons = [previousButton, nextButton, doneButton]
      .reduce(0) { $0 + gap + $1.intrinsicContentSize.width }
    let needed =
      metrics.leading + lead + Self.sharedFieldWidth + gap + longestCountWidth + buttons
      + metrics.trailing + trailingReserve

    return bounds.width < needed
  }

  public override func updateConstraints() {
    isOnTwoLines = wantsTwoLines

    let beside = countLabel.isHidden ? fieldBeforeButtons : fieldBeforeCount
    let wanted = isOnTwoLines ? twoLines : oneLine + beside
    let all = oneLine + twoLines + fieldBeforeCount + fieldBeforeButtons

    NSLayoutConstraint.deactivate(all.filter { !wanted.contains($0) })
    NSLayoutConstraint.activate(wanted)

    super.updateConstraints()
  }

  public var query: String {
    get { field.stringValue }
    set { field.stringValue = newValue }
  }

  /// Opens the bar, puts the keyboard in the field, and selects the query so typing replaces it.
  public func open() {
    isHidden = false
    window?.makeFirstResponder(field)
    field.selectText(nil)
  }

  /// Shows the bar without taking the keyboard, as Use Selection for Find does.
  public func reveal() {
    isHidden = false
  }

  public func close() {
    isHidden = true
    field.stringValue = ""
  }

  /// Shows the line about the matches, and lets the arrow buttons step when there is one to step to.
  public func update(status: String, hasMatch: Bool) {
    countLabel.stringValue = status
    countLabel.toolTip = status.isEmpty ? nil : status
    countLabel.isHidden = status.isEmpty
    needsUpdateConstraints = true
    previousButton.isEnabled = hasMatch
    nextButton.isEnabled = hasMatch
  }

  public func apply(_ tint: Tint) {
    wantsLayer = true
    layer?.cornerRadius = 6
    layer?.borderWidth = 1
    layer?.backgroundColor = tint.background.cgColor
    layer?.borderColor = tint.border.cgColor
    caption?.textColor = tint.caption
    countLabel.textColor = tint.count
  }

  @objc private func queryChanged() {
    onQuery?(field.stringValue)
  }

  @objc private func previousPressed() { onStep?(false) }

  @objc private func nextPressed() { onStep?(true) }

  @objc private func donePressed() { onClose?() }

  /// Return steps to the next match, Shift-Return to the previous one, and Escape closes the bar.
  /// Both return true so the field does not also send its own action.
  public func control(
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
