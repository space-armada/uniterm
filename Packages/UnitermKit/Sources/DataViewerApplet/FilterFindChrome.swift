import AppKit
import Theme

// MARK: Colors

/// The colors that tell the filter and the find apart, derived from the theme palette.
///
/// The filter is mauve and the find is amber, from the palette's yellow. A caption in an accent
/// color is drawn darker or lighter, toward the palette's text, until it reaches 4.5:1 against what
/// it sits on, so each flavor gets its own readable shade. Text on a match tint is the palette's
/// text or base, whichever reads better on that tint.
struct FilterFindColors {
  let filterAccent: NSColor
  let filterUnderline: NSColor
  let findStrip: NSColor
  let findBorder: NSColor
  let findAccent: NSColor
  let strongMatch: NSColor
  let paleMatch: NSColor
  let inkOnStrongMatch: NSColor
  let inkOnPaleMatch: NSColor

  static let textContrast = 4.5

  init(_ palette: ThemePalette) {
    let base = palette[.base].nsColor
    let text = palette[.text].nsColor
    let yellow = palette[.yellow].nsColor
    let mauve = palette[.mauve].nsColor

    filterAccent = Contrast.readable(mauve, on: base, toward: text)
    filterUnderline = mauve
    findStrip = Contrast.blend(yellow, alpha: 0.14, over: base)
    findBorder = Contrast.blend(yellow, alpha: 0.8, over: base)
    findAccent = Contrast.readable(yellow, on: findStrip, toward: text)
    let ink = { (tint: NSColor) -> NSColor in
      Contrast.ratio(text, tint) >= Contrast.ratio(base, tint) ? text : base
    }

    // The strong tint is as amber as it can be while its text still reads.
    var strong = Contrast.blend(yellow, alpha: 0.75, over: base)

    for alpha in stride(from: 0.75, through: 0.3, by: -0.05) {
      strong = Contrast.blend(yellow, alpha: alpha, over: base)

      if Contrast.ratio(ink(strong), strong) >= Self.textContrast { break }
    }

    strongMatch = strong
    paleMatch = Contrast.blend(yellow, alpha: 0.25, over: base)
    inkOnStrongMatch = ink(strongMatch)
    inkOnPaleMatch = ink(paleMatch)
  }
}

/// WCAG contrast for opaque sRGB colors.
enum Contrast {
  static func ratio(_ first: NSColor, _ second: NSColor) -> Double {
    let a = luminance(first)
    let b = luminance(second)

    return (max(a, b) + 0.05) / (min(a, b) + 0.05)
  }

  static func luminance(_ color: NSColor) -> Double {
    let rgb = color.usingColorSpace(.sRGB) ?? color

    func channel(_ value: CGFloat) -> Double {
      let value = Double(value)

      return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    return 0.2126 * channel(rgb.redComponent) + 0.7152 * channel(rgb.greenComponent)
      + 0.0722 * channel(rgb.blueComponent)
  }

  /// A translucent `color` laid over `background`, as one opaque color.
  static func blend(_ color: NSColor, alpha: CGFloat, over background: NSColor) -> NSColor {
    let back = background.usingColorSpace(.sRGB) ?? background

    return back.blended(withFraction: alpha, of: color.usingColorSpace(.sRGB) ?? color) ?? color
  }

  /// `color`, moved toward `ink` in steps until it reads at text contrast on `background`.
  static func readable(_ color: NSColor, on background: NSColor, toward ink: NSColor) -> NSColor {
    let start = color.usingColorSpace(.sRGB) ?? color

    for step in 0...10 {
      let candidate = start.blended(withFraction: CGFloat(step) / 10, of: ink) ?? ink

      if ratio(candidate, background) >= FilterFindColors.textContrast { return candidate }
    }

    return ink
  }
}

// MARK: Filter field

/// The filter's row count. Inside the field it is drawn over it and takes no click, so a click there
/// still starts editing. On its own line it takes the pointer, for its tooltip.
final class FilterCountLabel: NSTextField {
  var isBelowField = false

  override func hitTest(_ point: NSPoint) -> NSView? {
    isBelowField ? super.hitTest(point) : nil
  }
}

/// The filter's search field: a funnel where the magnifier would be, and the row count. The count is
/// drawn inside the field on the right, beside the clear button, or on a line under a field too
/// narrow for both it and the typed text. `FilterRow` holds the label and places it.
@MainActor
final class FilterField: NSSearchField {
  /// The least text room that still shows a short word and the caret.
  private static let shortWordWidth: CGFloat = 40

  private static let countGap: CGFloat = 6

  let countLabel = FilterCountLabel(labelWithString: "")

  /// The count as VoiceOver and the UI tests read it: static text that the field's cell lists.
  let countElement = NSAccessibilityElement()

  override class var cellClass: AnyClass? {
    get { FilterFieldCell.self }
    set {}
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)

    if let cell = cell as? NSSearchFieldCell {
      cell.searchButtonCell?.image = NSImage(
        systemSymbolName: "line.3.horizontal.decrease", accessibilityDescription: "Filter")
    }

    countLabel.font = .monospacedDigitSystemFont(
      ofSize: NSFont.smallSystemFontSize, weight: .regular)
    countLabel.alignment = .right
    countLabel.lineBreakMode = .byTruncatingTail
    countLabel.isHidden = true
    countLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    countLabel.setAccessibilityElement(false)
    countLabel.cell?.setAccessibilityElement(false)

    countElement.setAccessibilityRole(.staticText)
    countElement.setAccessibilityIdentifier("data-viewer-filter-count")
    countElement.setAccessibilityParent(cell)
    (cell as? FilterFieldCell)?.countElement = countElement
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  /// The row count, such as "5 of 250 rows", or empty for none.
  var count: String {
    get { countLabel.stringValue }
    set {
      guard newValue != countLabel.stringValue else { return }

      countLabel.stringValue = newValue
      countLabel.isHidden = newValue.isEmpty
      countElement.setAccessibilityValue(newValue)
      placementChanged()
    }
  }

  /// The longest `count` can be while the user types, for the rows loaded now. The count's place
  /// follows it, so the count does not jump in the middle of a word.
  var widestCount = "" {
    didSet {
      if widestCount != oldValue { placementChanged() }
    }
  }

  /// True while the count sits on a line under the field.
  var isCountBelow: Bool {
    get { countLabel.isBelowField }
    set {
      countLabel.isBelowField = newValue
      placementChanged()
    }
  }

  /// Whether the field, at its width now, holds the widest count and still shows a short word.
  var fitsCountInside: Bool {
    guard let cell = cell as? FilterFieldCell, let font = countLabel.font else { return true }

    // A label's cell pads its text by two points on each side.
    let widest = ceil((widestCount as NSString).size(withAttributes: [.font: font]).width) + 4
    let room = cell.unreservedTextWidth(forBounds: bounds) - widest - Self.countGap

    return room >= Self.shortWordWidth
  }

  private func placementChanged() {
    countLabel.toolTip = isCountBelow && !count.isEmpty ? count : nil
    needsLayout = true
    superview?.needsLayout = true
  }

  override func layout() {
    if let cell = cell as? FilterFieldCell {
      let inside = !countLabel.isHidden && !isCountBelow
      cell.reservedTrailing = inside ? ceil(countLabel.fittingSize.width) + Self.countGap : 0
    }

    super.layout()
    placeCountElement()
  }

  /// Puts the VoiceOver element where the label is drawn, which may be outside the field.
  func placeCountElement() {
    guard let holder = countLabel.superview else { return }

    // The parent's space has its origin at the bottom left.
    var frame = convert(countLabel.frame, from: holder)
    if isFlipped { frame.origin.y = bounds.height - frame.maxY }
    countElement.setAccessibilityFrameInParentSpace(frame)
  }
}

/// Keeps the typed text clear of the row count, and carries the count for VoiceOver.
///
/// A search field's accessibility element is its cell, not the field view, and the cell lists only
/// its own parts. The count is added to the cell's children, and it names the cell as its parent.
/// A child whose parent does not list it, as the label view would be, sends a walk of the tree in
/// a loop.
final class FilterFieldCell: NSSearchFieldCell {
  var reservedTrailing: CGFloat = 0
  weak var countElement: NSAccessibilityElement?

  override func accessibilityChildren() -> [Any]? {
    let own = super.accessibilityChildren() ?? []
    let count = countElement?.accessibilityValue() as? String ?? ""

    guard let countElement, !count.isEmpty else { return own }

    return own + [countElement]
  }

  func unreservedTextWidth(forBounds rect: NSRect) -> CGFloat {
    super.searchTextRect(forBounds: rect).width
  }

  override func searchTextRect(forBounds rect: NSRect) -> NSRect {
    var text = super.searchTextRect(forBounds: rect)
    text.size.width = max(0, text.width - reservedTrailing)

    return text
  }
}

// MARK: Captions

/// A small bold caption, such as "FILTER", in an accent color. It reads as a label for the control
/// beside it.
@MainActor
func makeCaption(_ text: String, label: String, identifier: String) -> NSTextField {
  let caption = NSTextField(labelWithString: text)
  caption.font = .systemFont(ofSize: NSFont.smallSystemFontSize - 1, weight: .bold)
  caption.setContentHuggingPriority(.required, for: .horizontal)
  caption.setContentCompressionResistancePriority(.required, for: .horizontal)
  caption.setAccessibilityLabel(label)
  caption.setAccessibilityIdentifier(identifier)

  return caption
}

// MARK: Filter row

/// The open file's name, the filter, and the Open button. They share one line while the filter field
/// has room to type. In a narrower pane the filter moves to a line of its own, below the other two.
/// The row count is inside the field, or on one more line under it when the field cannot hold it.
///
/// Only the constraints change between the shapes. The field never leaves its superview, which would
/// take the keyboard from it while a pane is resized.
@MainActor
final class FilterRow: NSView {
  /// The least the field may be on a shared line. It fits the funnel, the clear button, a count
  /// such as "5 of 250 rows", and a short word. A field too narrow for its count puts it below.
  private static let sharedFieldWidth: CGFloat = 190

  /// A long name shortens to this before the filter moves to its own line.
  private static let shortenedNameWidth: CGFloat = 80

  private static let nameGap: CGFloat = 12
  private static let captionGap: CGFloat = 4
  private static let gap: CGFloat = 8
  private static let lineGap: CGFloat = 4

  private let name: NSTextField?
  private let caption: NSTextField
  private let field: FilterField
  private let open: NSButton?
  private var countInside: [NSLayoutConstraint] = []
  private var countBelow: [NSLayoutConstraint] = []
  private var sharedLine: [NSLayoutConstraint] = []
  private var ownLine: [NSLayoutConstraint] = []

  /// True while the filter sits on a line of its own.
  private(set) var isFilterOnOwnLine = false

  /// A nested table passes no name and no button, so its filter always has the whole line.
  init(name: NSTextField?, caption: NSTextField, field: FilterField, open: NSButton?) {
    self.name = name
    self.caption = caption
    self.field = field
    self.open = open

    super.init(frame: .zero)

    translatesAutoresizingMaskIntoConstraints = false

    // The count comes after the field, so it is drawn over it.
    for view in [name, caption, field, field.countLabel, open].compactMap({ $0 as NSView? }) {
      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view)
    }

    // The trailing edges yield before the pane's first layout, when the row is zero wide.
    let fieldToEdge = field.trailingAnchor.constraint(equalTo: trailingAnchor)
    fieldToEdge.priority = .init(999)

    NSLayoutConstraint.activate([
      field.leadingAnchor.constraint(equalTo: caption.trailingAnchor, constant: Self.captionGap),
      caption.centerYAnchor.constraint(equalTo: field.centerYAnchor),
    ])

    constrainCount()

    let captionToEdge = caption.leadingAnchor.constraint(equalTo: leadingAnchor)

    guard let name, let open else {
      NSLayoutConstraint.activate([
        captionToEdge, fieldToEdge, field.topAnchor.constraint(equalTo: topAnchor),
      ])
      return
    }

    let openToEdge = open.trailingAnchor.constraint(equalTo: trailingAnchor)
    openToEdge.priority = .init(999)

    NSLayoutConstraint.activate([
      name.leadingAnchor.constraint(equalTo: leadingAnchor),
      name.centerYAnchor.constraint(equalTo: open.centerYAnchor),
      openToEdge,
    ])

    // The field has no width of its own. This one outranks the name, so the name shortens first.
    let fieldWidth = field.widthAnchor.constraint(
      greaterThanOrEqualToConstant: Self.sharedFieldWidth)
    fieldWidth.priority = .defaultHigh

    sharedLine = [
      caption.leadingAnchor.constraint(equalTo: name.trailingAnchor, constant: Self.nameGap),
      field.trailingAnchor.constraint(equalTo: open.leadingAnchor, constant: -Self.gap),
      field.topAnchor.constraint(equalTo: topAnchor),
      open.centerYAnchor.constraint(equalTo: field.centerYAnchor),
      fieldWidth,
    ]
    ownLine = [
      name.trailingAnchor.constraint(lessThanOrEqualTo: open.leadingAnchor, constant: -Self.gap),
      open.topAnchor.constraint(equalTo: topAnchor),
      field.topAnchor.constraint(equalTo: open.bottomAnchor, constant: Self.lineGap),
      captionToEdge,
      fieldToEdge,
    ]
    NSLayoutConstraint.activate(sharedLine)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  private func constrainCount() {
    let count = field.countLabel

    // The clear button keeps its distance from the trailing edge at any width.
    let nominal = NSRect(x: 0, y: 0, width: 200, height: field.intrinsicContentSize.height)
    let cancel = (field.cell as? NSSearchFieldCell)?.cancelButtonRect(forBounds: nominal) ?? nominal
    let inset =
      nominal.width - cancel.minX + 2 + count.alignmentRectInsets.right
      - field.alignmentRectInsets.right

    // Anchors join alignment rects, and these line up the two frames.
    let trailing = field.alignmentRectInsets.right - count.alignmentRectInsets.right
    let leading = count.alignmentRectInsets.left

    countInside = [
      field.bottomAnchor.constraint(equalTo: bottomAnchor),
      count.trailingAnchor.constraint(equalTo: field.trailingAnchor, constant: -inset),
      count.centerYAnchor.constraint(equalTo: field.centerYAnchor),
    ]

    // A count longer than the row is cut at its tail. The row is zero wide before its first layout.
    let countFromEdge = count.leadingAnchor.constraint(
      greaterThanOrEqualTo: leadingAnchor, constant: leading)
    countFromEdge.priority = .init(999)

    countBelow = [
      count.topAnchor.constraint(equalTo: field.bottomAnchor, constant: Self.lineGap),
      count.bottomAnchor.constraint(equalTo: bottomAnchor),
      count.trailingAnchor.constraint(equalTo: field.trailingAnchor, constant: trailing),
      countFromEdge,
    ]
    NSLayoutConstraint.activate(countInside)
  }

  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    fit()
  }

  /// Asks for the other shape when the width and the name call for it. A size usually arrives in the
  /// middle of a layout pass, and a constraint changed there leaves the row out of place. So the
  /// change waits for `updateConstraints`.
  func fit() {
    if wantsOwnLine != isFilterOnOwnLine { needsUpdateConstraints = true }
  }

  /// The count's place depends on the field's width, which is known only once the field is laid out.
  override func layout() {
    super.layout()

    if wantsCountBelow != field.isCountBelow { needsUpdateConstraints = true }
    field.placeCountElement()
  }

  override func updateConstraints() {
    if wantsOwnLine != isFilterOnOwnLine {
      isFilterOnOwnLine.toggle()
      NSLayoutConstraint.deactivate(isFilterOnOwnLine ? sharedLine : ownLine)
      NSLayoutConstraint.activate(isFilterOnOwnLine ? ownLine : sharedLine)
    }

    let below = wantsCountBelow

    if below != field.isCountBelow {
      field.isCountBelow = below
      NSLayoutConstraint.deactivate(below ? countInside : countBelow)
      NSLayoutConstraint.activate(below ? countBelow : countInside)
    }

    super.updateConstraints()
  }

  private var wantsCountBelow: Bool {
    guard field.bounds.width > 0 else { return field.isCountBelow }

    return !field.count.isEmpty && !field.fitsCountInside
  }

  private var wantsOwnLine: Bool {
    guard let name, let open, bounds.width > 0 else { return isFilterOnOwnLine }

    let nameWidth = min(name.intrinsicContentSize.width, Self.shortenedNameWidth)
    let needed =
      nameWidth + Self.nameGap + caption.intrinsicContentSize.width + Self.captionGap
      + Self.sharedFieldWidth + Self.gap + open.intrinsicContentSize.width

    return bounds.width < needed
  }
}

// MARK: Find strip

/// The find bar: its own tinted strip with an amber border, a caption, the query, the match count,
/// previous and next buttons, and Done.
@MainActor
final class FindStrip: NSView {
  let caption = makeCaption("FIND", label: "Find", identifier: "data-viewer-find-caption")
  let previousButton = NSButton()
  let nextButton = NSButton()
  let doneButton = NSButton(title: "Done", target: nil, action: nil)
  private let row = NSStackView()

  var onStep: ((Bool) -> Void)?
  var onDone: (() -> Void)?

  init(field: NSSearchField, count: NSTextField, suffix: String) {
    super.init(frame: .zero)

    wantsLayer = true
    layer?.cornerRadius = 6
    layer?.borderWidth = 1
    setAccessibilityIdentifier("data-viewer-find-bar\(suffix)")

    configure(previousButton, symbol: "chevron.up", label: "Previous match", id: "previous")
    configure(nextButton, symbol: "chevron.down", label: "Next match", id: "next")
    previousButton.action = #selector(previousPressed)
    nextButton.action = #selector(nextPressed)

    doneButton.bezelStyle = .rounded
    doneButton.controlSize = .small
    doneButton.target = self
    doneButton.action = #selector(donePressed)
    doneButton.setAccessibilityLabel("Close the find bar")
    doneButton.setAccessibilityIdentifier("data-viewer-find-done\(suffix)")

    for view in [caption, field, count, previousButton, nextButton, doneButton] as [NSView] {
      row.addArrangedSubview(view)
    }

    row.orientation = .horizontal
    row.spacing = 6
    row.alignment = .centerY
    row.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 6)
    row.translatesAutoresizingMaskIntoConstraints = false
    addSubview(row)

    NSLayoutConstraint.activate([
      row.leadingAnchor.constraint(equalTo: leadingAnchor),
      row.trailingAnchor.constraint(equalTo: trailingAnchor),
      row.topAnchor.constraint(equalTo: topAnchor),
      row.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) is not supported")
  }

  private func configure(_ button: NSButton, symbol: String, label: String, id: String) {
    button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    button.bezelStyle = .texturedRounded
    button.controlSize = .small
    button.target = self
    button.toolTip = label
    button.setAccessibilityLabel(label)
    button.setAccessibilityIdentifier("data-viewer-find-\(id)")
  }

  func apply(_ colors: FilterFindColors) {
    layer?.backgroundColor = colors.findStrip.cgColor
    layer?.borderColor = colors.findBorder.cgColor
    caption.textColor = colors.findAccent
  }

  func update(hasMatch: Bool) {
    previousButton.isEnabled = hasMatch
    nextButton.isEnabled = hasMatch
  }

  @objc private func previousPressed() { onStep?(false) }

  @objc private func nextPressed() { onStep?(true) }

  @objc private func donePressed() { onDone?() }
}
