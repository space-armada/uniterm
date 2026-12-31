import AppKit
import AppletKit
import DocumentTestSupport
import XCTest

@testable import TextViewerApplet
@testable import TextViewerModel

/// Where the find bar puts its controls at each width of the pane. The window shows that the bar
/// lays out and keeps the keyboard. It cannot show how the bar looks on screen.
@MainActor
final class FindBarLayoutTests: XCTestCase {
  private var windows: [NSWindow] = []

  /// A pane's content at a size of its own, inside a window that stays wide, so no constraint in the
  /// content can widen it.
  private func host(_ view: NSView, width: CGFloat, height: CGFloat = 300) {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 900, height: 500), styleMask: [.titled],
      backing: .buffered, defer: false)
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 500))

    window.contentView = root
    view.translatesAutoresizingMaskIntoConstraints = true
    root.addSubview(view)
    windows.append(window)

    resize(view, width: width, height: height)
  }

  private func resize(_ view: NSView, width: CGFloat, height: CGFloat = 300) {
    view.frame = NSRect(x: 0, y: 0, width: width, height: height)
    view.layoutSubtreeIfNeeded()
    view.layoutSubtreeIfNeeded()
  }

  private func makeApplet() throws -> TextViewerApplet {
    let scratch = try Scratch(self)
    let applet = Harness.applet(startDirectory: scratch.url.path)

    addTeardownBlock { @MainActor in applet.close() }

    return applet
  }

  private func state(matches: Int, capped: Bool = false, current: Int = 0) -> FindState {
    var state = FindState()

    state.query = "a"
    state.matchCount = matches
    state.current = current
    state.capped = capped

    return state
  }

  private var short: FindState { state(matches: 12) }

  /// The longest line any engine can make the bar show.
  private var longest: FindState {
    state(
      matches: FindMatching.maxMatches, capped: true, current: FindMatching.maxMatches - 1)
  }

  private func buttons(_ bar: FindBar) throws -> [NSButton] {
    func find(_ identifier: String, in view: NSView) -> NSButton? {
      if let button = view as? NSButton, button.accessibilityIdentifier() == identifier {
        return button
      }

      return view.subviews.lazy.compactMap { find(identifier, in: $0) }.first
    }

    return try ["previous", "next", "close"].map {
      try XCTUnwrap(find("text-viewer-find-\($0)", in: bar))
    }
  }

  /// A control's alignment rect in the pane's content, which counts from the top.
  private func rect(_ view: NSView, in content: TextViewerView) -> NSRect {
    content.convert(view.alignmentRect(forFrame: view.frame), from: view.superview)
  }

  private func assertWhole(
    _ view: NSView, in content: TextViewerView, _ what: String = "",
    file: StaticString = #filePath, line: UInt = #line
  ) {
    let frame = rect(view, in: content)
    let bar = content.convert(content.findBar.bounds, from: content.findBar)

    XCTAssertGreaterThanOrEqual(
      frame.width, view.intrinsicContentSize.width - 0.5,
      "\(view.accessibilityIdentifier()) is cut \(what)", file: file, line: line)
    XCTAssertTrue(
      bar.insetBy(dx: -0.5, dy: -0.5).contains(frame),
      "\(view.accessibilityIdentifier()) at \(frame) leaves the bar \(bar) \(what)",
      file: file, line: line)
  }

  private func assertTwoLines(
    _ content: TextViewerView, _ what: String = "",
    file: StaticString = #filePath, line: UInt = #line
  ) throws {
    let bar = content.findBar
    let field = rect(bar.field, in: content)

    XCTAssertEqual(bar.frame.height, 60, accuracy: 0.5, what, file: file, line: line)

    for button in try buttons(bar) {
      assertWhole(button, in: content, what, file: file, line: line)
      XCTAssertGreaterThanOrEqual(
        rect(button, in: content).minY, field.maxY, "a button shares the field's line \(what)",
        file: file, line: line)
    }
  }

  private func assertOneLine(
    _ content: TextViewerView, _ what: String = "",
    file: StaticString = #filePath, line: UInt = #line
  ) throws {
    let bar = content.findBar
    let field = rect(bar.field, in: content)

    XCTAssertEqual(bar.frame.height, 28, accuracy: 0.5, what, file: file, line: line)
    XCTAssertGreaterThanOrEqual(field.width, 160, what, file: file, line: line)
    assertWhole(bar.countLabel, in: content, what, file: file, line: line)

    for button in try buttons(bar) {
      assertWhole(button, in: content, what, file: file, line: line)
      XCTAssertEqual(
        rect(button, in: content).midY, field.midY, accuracy: 1, what, file: file, line: line)
    }
  }

  /// Catches a find bar whose arrow buttons, which show no words, say nothing to a resting pointer.
  func testTheArrowButtonsNameThemselvesToThePointer() throws {
    let applet = try makeApplet()

    XCTAssertEqual(
      try buttons(applet.content.findBar).prefix(2).map(\.toolTip),
      ["Previous match", "Next match"])
  }

  /// Catches a bar opened in a narrow pane that squeezes its count and buttons to nothing.
  func testABarOpenedInANarrowPaneShowsItsCountAndButtonsUnderTheField() throws {
    let applet = try makeApplet()
    let content = applet.content

    host(content, width: 196)
    content.findBar.open()
    content.findBar.update(short)
    resize(content, width: 196)

    try assertTwoLines(content)
    assertWhole(content.findBar.countLabel, in: content)

    let field = rect(content.findBar.field, in: content)

    XCTAssertEqual(field.minX, 10, accuracy: 0.5)
    XCTAssertEqual(field.maxX, 186, accuracy: 0.5)
    XCTAssertEqual(rect(try buttons(content.findBar)[2], in: content).maxX, 186, accuracy: 0.5)
  }

  /// Catches a shape that does not follow a resize with find open, and a switch that takes the
  /// keyboard from the field.
  func testResizingSwitchesTheShapeAndTheFieldKeepsTheKeyboard() throws {
    let applet = try makeApplet()
    let content = applet.content
    let bar = content.findBar

    host(content, width: 700)
    bar.open()
    bar.update(short)
    resize(content, width: 700)

    let editor = try XCTUnwrap(bar.field.currentEditor())
    let parent = bar.field.superview

    try assertOneLine(content)

    for width: CGFloat in [300, 700, 196, 700] {
      resize(content, width: width)

      if width < 394 {
        try assertTwoLines(content, "at \(width)")
      } else {
        try assertOneLine(content, "at \(width)")
      }

      XCTAssertTrue(content.window?.firstResponder === editor, "the keyboard left at \(width)")
      XCTAssertTrue(bar.field.superview === parent)
    }
  }

  /// Catches a shape picked by the count shown now, which would move the buttons as the count
  /// changes, and a threshold that lets the longest count squeeze a one-line bar.
  func testTheBarsWidthAlonePicksTheShapeAndTheLongestCountFitsOneLine() throws {
    let applet = try makeApplet()
    let content = applet.content
    let bar = content.findBar

    host(content, width: 400)
    bar.open()

    for state in [FindState(), short, longest] {
      bar.update(state)
      resize(content, width: 400)
      XCTAssertEqual(bar.frame.height, 28, accuracy: 0.5, state.status)

      resize(content, width: 385)
      try assertTwoLines(content, "with '\(state.status)'")
    }

    resize(content, width: 400)
    try assertOneLine(content)
  }

  /// Catches a count too long for the second line that pushes a button out, or that leaves no way
  /// to read the whole of it.
  func testACountTooLongForItsLineIsCutAndKeepsItsWholeText() throws {
    let applet = try makeApplet()
    let content = applet.content
    let bar = content.findBar

    host(content, width: 196)
    bar.open()
    bar.update(longest)
    resize(content, width: 196)

    try assertTwoLines(content)

    let count = rect(bar.countLabel, in: content)

    XCTAssertLessThan(count.width, bar.countLabel.intrinsicContentSize.width)
    XCTAssertGreaterThan(count.width, 40)
    XCTAssertGreaterThanOrEqual(count.minX, 9.5)
    XCTAssertEqual(bar.countLabel.lineBreakMode, .byTruncatingTail)
    XCTAssertEqual(bar.countLabel.toolTip, longest.status)
    XCTAssertEqual(bar.countLabel.accessibilityValue() as? String, longest.status)

    bar.update(FindState())
    XCTAssertNil(bar.countLabel.toolTip)
  }

  /// Catches a badge's reserve that narrows the second line too, and a reserve that arrives while
  /// the bar shows without the shape being picked again.
  func testABadgesReserveNarrowsTheTopLineOnlyAndPicksTheShapeAgain() throws {
    let applet = try makeApplet()
    let content = applet.content
    let bar = content.findBar

    host(content, width: 420)
    bar.open()
    bar.update(longest)
    resize(content, width: 420)
    try assertOneLine(content)

    bar.trailingReserve = 40
    resize(content, width: 420)
    try assertTwoLines(content)
    XCTAssertEqual(rect(bar.field, in: content).maxX, 420 - 50, accuracy: 0.5)
    XCTAssertEqual(rect(try buttons(bar)[2], in: content).maxX, 410, accuracy: 0.5)

    bar.trailingReserve = 0
    resize(content, width: 420)
    try assertOneLine(content)
    XCTAssertEqual(rect(try buttons(bar)[2], in: content).maxX, 410, accuracy: 0.5)
  }

  /// Catches a shape picked by the pane's width instead of the bar's, which the contents sidebar
  /// makes narrower than the pane.
  func testTheContentsSidebarNarrowsTheBarIntoTwoLines() throws {
    let applet = try makeApplet()
    let content = applet.content

    host(content, width: 600)
    content.findBar.open()
    content.findBar.update(longest)
    resize(content, width: 600)
    try assertOneLine(content)

    content.sidebar.isHidden = false
    resize(content, width: 600)

    try assertTwoLines(content)
    assertWhole(content.findBar.countLabel, in: content)
  }

  /// Catches a two-line bar that does not fit a short pane whose tab bar takes its own height.
  func testAShortNarrowPaneWithTabsHoldsBothLines() throws {
    let scratch = try Scratch(self)
    let applet = Harness.applet(startDirectory: scratch.url.path)

    addTeardownBlock { @MainActor in applet.close() }

    for name in ["a.pdf", "b.pdf"] {
      applet.addTab(
        opening: try scratch.write(name, DocumentFixtures.pdf(pages: [name])),
        startDirectory: scratch.url.path, for: nil)
    }

    XCTAssertTrue(applet.publishedTabs.showsBar)

    host(applet.view, width: 196, height: 100)

    let tabBarHeight = 100 - applet.content.frame.height

    XCTAssertGreaterThan(tabBarHeight, 0)
    resize(applet.view, width: 196, height: 68 + tabBarHeight)

    let content = applet.content

    content.findBar.open()
    content.findBar.update(short)
    resize(applet.view, width: 196, height: 68 + tabBarHeight)

    XCTAssertEqual(content.frame.height, 68, accuracy: 0.5)
    try assertTwoLines(content)
    assertWhole(content.findBar.countLabel, in: content)
    XCTAssertEqual(content.documentArea.frame.height, 8, accuracy: 0.5)
  }
}
