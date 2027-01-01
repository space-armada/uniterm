import AppKit
import AppletTestSupport
import DirectoryTestSupport
import SourceTestSupport
import StatusKit
import TableData
import Theme
import XCTest

@testable import DataViewerApplet

/// The table's cells as the user sees them: their colors, widths, and alignment, read from the
/// views the table makes for its rows.
@MainActor
final class DataViewerViewTests: XCTestCase {
  private func hosted(_ view: NSView, width: CGFloat = 800, height: CGFloat = 400) -> NSWindow {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    window.layoutIfNeeded()
    addTeardownBlock { window.close() }

    return window
  }

  /// The text field a row shows at a column, with the row selected and emphasized the way a
  /// focused table draws it.
  private func emphasizedField(_ table: NSTableView, row: Int, column: Int) -> NSTextField? {
    table.layoutSubtreeIfNeeded()

    guard let rowView = table.rowView(atRow: row, makeIfNecessary: true) else { return nil }

    rowView.isSelected = true
    rowView.isEmphasized = true

    let cell = rowView.view(atColumn: column)

    return (cell as? NSTableCellView)?.textField ?? cell as? NSTextField
  }

  // MARK: Selection

  /// Catches cell text drawn in a fixed palette color over the blue of a selected row. Dark text,
  /// the nested-cell blue, and the muted null color all vanish there on the light palette. Every
  /// kind of cell must reach text contrast against the selection, in the pane and in a nested
  /// popover's table. It cannot prove how the row view paints, only the colors the cells ask for.
  func testASelectedRowsTextIsReadableOnTheLightPalette() async throws {
    let scratch = try Scratch(self)
    let file = try scratch.write(
      "kinds.json", #"[{"name":"ann","list":[1,2],"gone":null,"n":3}]"#)
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    _ = hosted(applet.view)

    applet.apply(.latte)
    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    let nested = NestedTable(
      bytes: Array(#"[{"x":"y","z":null,"w":[1]}]"#.utf8), title: "items", budget: makeBudget(),
      sources: .testing(),
      palette: .latte)
    addTeardownBlock { nested.close() }
    _ = hosted(nested.view)
    _ = await eventually { nested.session.phase == .loaded }

    let selection = Self.resolved(.selectedContentBackgroundColor, in: applet.view)

    for (view, columns) in [(applet.content, 4), (nested.view, 3)] {
      for column in 0..<columns {
        guard let field = emphasizedField(view.tableView, row: 0, column: column),
          let color = field.textColor
        else { return XCTFail("no cell at column \(column)") }

        let ratio = Self.contrast(Self.resolved(color, in: view), selection)
        XCTAssertGreaterThanOrEqual(
          ratio, 4.5, "\(field.stringValue) at column \(column) reads at \(ratio):1")
      }
    }
  }

  /// Catches a cell that keeps its selected color after the selection moves away, which would draw
  /// white text on the light background.
  func testADeselectedRowGetsItsPaletteColorBack() async throws {
    let scratch = try Scratch(self)
    let file = try scratch.write("a.csv", "name\nann\n")
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    _ = hosted(applet.view)

    applet.apply(.latte)
    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    let table = applet.content.tableView
    guard let field = emphasizedField(table, row: 0, column: 0),
      let rowView = table.rowView(atRow: 0, makeIfNecessary: false)
    else { return XCTFail("no cell") }

    rowView.isSelected = false

    XCTAssertEqual(field.textColor, ThemePalette.latte[.text].nsColor)
  }

  // MARK: Wide tables

  /// Five objects of 1,100 keys each, which fill the 1,000-column cap and its `(more keys)` cell.
  private func wideJSON(_ scratch: Scratch) throws -> URL {
    let rows = (0..<5).map { row in
      "{" + (0..<1_100).map { #""key\#($0)":"value \#(row)-\#($0)""# }.joined(separator: ",")
        + "}"
    }

    return try scratch.write("wide.json", "[" + rows.joined(separator: ",") + "]")
  }

  private func cellCount(_ table: NSTableView, row: Int) -> Int {
    table.rowView(atRow: row, makeIfNecessary: false)?.subviews.filter { $0 is DataCell }.count
      ?? 0
  }

  /// Catches a table that makes a cell view for every column of each row it shows. A view-based
  /// table does that by default, and with 1,000 columns each reload made thousands of views on the
  /// main thread. The cells stay near the visible columns, and a scroll to the far edge fills the
  /// cells there and lets the first ones go.
  func testAWideTableMakesCellsOnlyNearTheVisibleColumns() async throws {
    let scratch = try Scratch(self)
    let file = try wideJSON(scratch)
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    let window = hosted(applet.view, width: 900, height: 500)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded && !applet.content.isAddingColumns }

    let table = applet.content.tableView
    XCTAssertEqual(table.numberOfColumns, 1_001)

    window.layoutIfNeeded()

    let visible = table.columnIndexes(in: table.visibleRect).count
    XCTAssertGreaterThan(cellCount(table, row: 0), 0)
    XCTAssertLessThanOrEqual(cellCount(table, row: 0), 3 * visible + 2)

    table.scrollColumnToVisible(1_000)
    window.layoutIfNeeded()

    let last = table.rowView(atRow: 0, makeIfNecessary: false)?.view(atColumn: 1_000) as? DataCell
    XCTAssertNotNil(last, "no cell at the far edge after the scroll")
    XCTAssertNil(table.rowView(atRow: 0, makeIfNecessary: false)?.view(atColumn: 0))
    XCTAssertLessThanOrEqual(cellCount(table, row: 0), 3 * visible + 2)
  }

  /// Catches a table that adds all of a wide file's columns in one turn of the run loop.
  /// `addTableColumn` grows slower with each column, so 1,000 at once held the main thread for
  /// close to half a second. The first turn adds one batch, and the rest follow.
  func testAWideTableAddsItsColumnsInBatches() async throws {
    let scratch = try Scratch(self)
    let session = TableSession(budget: makeBudget(), sources: .testing())
    session.load(.file(try wideJSON(scratch)))
    _ = await eventually { session.phase == .loaded }

    // The view's first show runs in its initializer, against the loaded session.
    let view = DataViewerView(session: session)
    XCTAssertEqual(view.tableView.numberOfColumns, DataViewerView.columnBatch)

    let filled = await eventually { view.tableView.numberOfColumns == 1_001 }
    XCTAssertTrue(filled)
    XCTAssertEqual(view.tableView.tableColumns.last?.title, "(more keys)")
  }

  /// Catches a pane that says only "Loading" while a file opens, or that forgets which file. The
  /// pane names the file from the moment the open starts.
  func testAFileOnItsWayInNamesItself() async throws {
    let scratch = try Scratch(self)
    let file = try scratch.write("people.csv", "name\nann\n")
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)

    guard case .loading(let text, _) = applet.content.body else {
      return XCTFail("no loading state: \(applet.content.body)")
    }

    XCTAssertEqual(text, "Opening people.csv\u{2026}")
    XCTAssertFalse(applet.content.progress.isHidden)

    _ = await eventually { applet.session.phase == .loaded }
    XCTAssertEqual(applet.content.body, .table)
    XCTAssertTrue(applet.content.progress.isHidden)
  }

  // MARK: Column widths

  /// Catches columns that all start at one fixed width. A short column wastes room and a long one
  /// cuts its text early. Each starts as wide as its header and its widest sampled value, within
  /// the bounds, and the long one stops at the maximum so its popover carries the rest.
  func testColumnsStartAsWideAsTheirContent() async throws {
    let scratch = try Scratch(self)
    let long = String(repeating: "word ", count: 80)
    let file = try scratch.write(
      "a.csv", "id,city,note\n1,Lisbon,short\n22,Ulaanbaatar,\(long)\n")
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    _ = hosted(applet.view)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    let widths = applet.content.tableView.tableColumns.map(\.width)
    XCTAssertEqual(widths.count, 3)
    XCTAssertEqual(widths[0], ColumnWidth.minimum, "a two-digit column starts at the minimum")
    XCTAssertGreaterThan(widths[1], widths[0])
    XCTAssertLessThan(widths[1], ColumnWidth.maximum)
    XCTAssertEqual(widths[2], ColumnWidth.maximum)

    let cityText = ("Ulaanbaatar" as NSString).size(withAttributes: [.font: DataCell.font]).width
    XCTAssertGreaterThanOrEqual(widths[1], cityText + ColumnWidth.cellPadding)
  }

  /// Catches a numeric column measured in the plain font and then drawn in tabular digits, which
  /// are wider, so its numbers end in an ellipsis.
  func testANumericColumnIsWideEnoughForItsTabularDigits() async throws {
    let scratch = try Scratch(self)
    let file = try scratch.write("a.csv", "n\n1111111111\n2\n")
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    _ = hosted(applet.view)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.numericColumns == IndexSet([0]) }

    let needed =
      ("1111111111" as NSString).size(withAttributes: [.font: DataCell.numberFont]).width
      + ColumnWidth.cellPadding

    XCTAssertGreaterThanOrEqual(applet.content.tableView.tableColumns[0].width, needed)
  }

  /// Catches a width the view sets again over one the user chose. A column resized by hand keeps
  /// its width through later refreshes, such as a filter.
  func testAColumnResizedByHandKeepsItsWidth() async throws {
    let scratch = try Scratch(self)
    let file = try scratch.write("a.csv", "id,city\n1,Lisbon\n2,Oslo\n")
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    _ = hosted(applet.view)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    let column = applet.content.tableView.tableColumns[1]
    column.width = 250

    applet.session.setFilter("o")
    _ = await eventually { applet.session.visibleCount == 2 }

    XCTAssertEqual(column.width, 250)
  }

  // MARK: Alignment

  /// Catches numbers set flush left, where their places do not line up. A numeric column's cells
  /// and its header sit on the right, and a text column stays on the left.
  func testANumericColumnIsRightAligned() async throws {
    let scratch = try Scratch(self)
    let file = try scratch.write("a.csv", "name,amount\nann,3\nbob,1250.5\n")
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    _ = hosted(applet.view)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.numericColumns == IndexSet([1]) }

    let table = applet.content.tableView
    table.layoutSubtreeIfNeeded()

    let cells = (0..<2).map {
      table.rowView(atRow: 0, makeIfNecessary: true)?.view(atColumn: $0) as? DataCell
    }

    XCTAssertEqual(cells[0]?.label.alignment, .left)
    XCTAssertEqual(cells[1]?.label.alignment, .right)
    XCTAssertEqual(table.tableColumns[0].headerCell.alignment, .left)
    XCTAssertEqual(table.tableColumns[1].headerCell.alignment, .right)
  }

  // MARK: Whole values

  private func privatePasteboard() -> NSPasteboard {
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("uniterm-test-\(UUID().uuidString)"))
    addTeardownBlock { pasteboard.releaseGlobally() }

    return pasteboard
  }

  /// Catches a long cell that the table cuts with no way to read the rest. A double click opens
  /// the whole value, past the table's own 2,000-byte cut, and Copy puts all of it on the
  /// pasteboard the pane was given. The test never touches the system clipboard.
  func testOpeningATextCellShowsAndCopiesItsWholeValue() async throws {
    let scratch = try Scratch(self)
    let long = String(repeating: "abcdefghij", count: 400) + "END"
    let file = try scratch.write("a.csv", "id,note\n7,\(long)\n")
    let pasteboard = privatePasteboard()
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing(),
      pasteboard: pasteboard)
    _ = hosted(applet.view)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    applet.content.openCell(row: 0, column: 1)

    let popover = try XCTUnwrap(applet.valuePopover)
    XCTAssertEqual(popover.textView.string, long)
    XCTAssertFalse(popover.textView.isEditable)
    XCTAssertTrue(popover.textView.isSelectable)

    popover.copyValue()
    XCTAssertEqual(pasteboard.string(forType: .string), long)
    XCTAssertEqual(popover.copyButton.title, "Copied")
  }

  /// Catches a Copy that reads "Copied" for a write that failed, or goes on reading it from an
  /// earlier press, and one that tells the user nothing of it.
  func testAFailedCopyOfAValueSaysSoAndNeverReadsCopied() async throws {
    let scratch = try Scratch(self)
    let file = try scratch.write("a.csv", "id,note\n7,hello\n")
    let pasteboard = privatePasteboard()
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing(),
      pasteboard: pasteboard)
    let host = RecordingHost()
    applet.host = host
    _ = hosted(applet.view)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    applet.content.openCell(row: 0, column: 1)

    let popover = try XCTUnwrap(applet.valuePopover)

    popover.copyValue()
    XCTAssertEqual(popover.copyButton.title, "Copied")

    popover.textWriter.setString = { _, _ in false }
    popover.copyValue()

    XCTAssertEqual(popover.copyButton.title, "Copy")
    XCTAssertEqual(host.sent.last?.text, "The value could not be copied.")
    XCTAssertEqual(host.sent.last?.level, .warning)

    popover.textWriter.setString = { _, board in
      board.clearContents()
      board.setString("another program's", forType: .string)
      return false
    }
    popover.copyValue()

    XCTAssertEqual(popover.copyButton.title, "Copy")
    XCTAssertEqual(
      host.sent.last?.text,
      "Nothing was copied. The clipboard changed while the value was being copied.")
    XCTAssertEqual(pasteboard.string(forType: .string), "another program's")
  }

  /// Catches a failed Copy that no one hears of because its value was opened in a nested table.
  func testAFailedCopyInANestedTableSaysSo() async throws {
    let scratch = try Scratch(self)
    let file = try scratch.write("a.json", #"[{"list":[{"a":"x"}]}]"#)
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing(),
      pasteboard: privatePasteboard())
    let host = RecordingHost()
    applet.host = host
    _ = hosted(applet.view)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    applet.content.openCell(row: 0, column: 0)

    let nested = try XCTUnwrap(applet.selected.nested)

    // The nested table's popover is not on screen in a test, so the value's popover is anchored to
    // the pane.
    nested.view.onShowValue?(
      ValueRequest(text: "x", title: "a", rect: applet.content.bounds, anchor: applet.content))

    let popover = try XCTUnwrap(nested.valuePopover)

    popover.textWriter.setString = { _, _ in false }
    popover.copyValue()

    XCTAssertEqual(host.sent.last?.text, "The value could not be copied.")
  }

  /// Catches a nested cell that opens as text, and an empty cell that opens an empty popover. A
  /// nested cell keeps its table, and an empty one opens nothing.
  func testOnlyCellsWithAPlainValueOpenAsText() async throws {
    let scratch = try Scratch(self)
    let file = try scratch.write("a.json", #"[{"n":12,"list":[1],"gone":null}]"#)
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing(),
      pasteboard: privatePasteboard())
    _ = hosted(applet.view)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    applet.content.openCell(row: 0, column: 0)
    XCTAssertEqual(applet.valuePopover?.textView.string, "12")

    var expanded = 0
    let showValue = applet.content.onShowValue
    applet.content.onExpand = { _ in expanded += 1 }
    applet.content.onShowValue = { request in
      XCTFail("\(request.title) opened as text")
      showValue?(request)
    }

    applet.content.openCell(row: 0, column: 1)
    applet.content.openCell(row: 0, column: 2)
    XCTAssertEqual(expanded, 1)
  }

  // MARK: The file row

  /// Catches a pane that shows a table with no way to tell which file it is, and no way to open
  /// another without the File menu. The row beside the filter names the file, and its Open button
  /// runs the pane-local Open, which replaces the file.
  func testTheFileRowNamesTheFileAndItsOpenButtonReplacesIt() async throws {
    let scratch = try Scratch(self)
    let first = try scratch.write("first.csv", "a\n1\n")
    let second = try scratch.write("second.csv", "b\n2\n")
    var asked = 0
    let applet = DataViewerApplet(
      startDirectory: scratch.url.path, budget: makeBudget(),
      directories: DirectoryResolver.testing(), sources: .testing(),
      picker: { _, _ in
        asked += 1
        return [second]
      })
    _ = hosted(applet.view)

    try applet.replaceSource(with: first, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    XCTAssertEqual(applet.content.fileNameLabel.stringValue, "first.csv")
    XCTAssertFalse(applet.content.headerOpenButton.isHidden)

    applet.content.headerOpenButton.performClick(nil)

    let replaced = await eventually {
      applet.title == "second.csv" && applet.session.phase == .loaded
    }
    XCTAssertTrue(replaced)
    XCTAssertEqual(asked, 1)
    XCTAssertEqual(applet.content.fileNameLabel.stringValue, "second.csv")
  }

  /// Catches a nested popover that offers to open a file, which would replace the file under it.
  func testANestedTableHasNoFileRowControls() {
    let nested = NestedTable(
      bytes: Array(#"[{"x":1}]"#.utf8), title: "items", budget: makeBudget(), sources: .testing(),
      palette: .latte)
    addTeardownBlock { nested.close() }

    XCTAssertTrue(nested.view.headerOpenButton.isHidden)
    XCTAssertTrue(nested.view.fileNameLabel.isHidden)
  }

  // MARK: Edge jumps

  private func jumpHidden(_ view: DataViewerView) -> [EdgeJumps.Edge: Bool] {
    view.edgeJumps.buttons.mapValues(\.isHidden)
  }

  /// Catches arrows that cover a small table, and arrows missing from a wide one. The column pair
  /// shows when the columns pass ten times the columns in view, and the row pair stays hidden for
  /// five rows. The last-column arrow scrolls the last column into view, and the first-column
  /// arrow brings the first one back.
  func testAWideTableShowsTheColumnArrowsAndTheyReachBothEdges() async throws {
    let scratch = try Scratch(self)
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    let window = hosted(applet.view, width: 900, height: 500)

    try applet.replaceSource(with: try wideJSON(scratch), startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded && !applet.content.isAddingColumns }
    window.layoutIfNeeded()
    applet.content.updateEdgeJumps()

    let hidden = jumpHidden(applet.content)
    XCTAssertEqual(hidden[.firstColumn], false)
    XCTAssertEqual(hidden[.lastColumn], false)
    XCTAssertEqual(hidden[.firstRow], true)
    XCTAssertEqual(hidden[.lastRow], true)

    let table = applet.content.tableView
    applet.content.edgeJumps.buttons[.lastColumn]?.performClick(nil)
    XCTAssertTrue(table.columnIndexes(in: table.visibleRect).contains(1_000))

    applet.content.edgeJumps.buttons[.firstColumn]?.performClick(nil)
    XCTAssertTrue(table.columnIndexes(in: table.visibleRect).contains(0))

    for edge in EdgeJumps.Edge.allCases {
      XCTAssertEqual(applet.content.edgeJumps.buttons[edge]?.accessibilityLabel(), edge.label)
    }
  }

  /// Catches row arrows that never follow the pane's size. A tall file in a short pane shows them,
  /// and the same file in a pane tall enough to hold a tenth of it hides them again.
  func testTheRowArrowsFollowThePanesHeight() async throws {
    let scratch = try Scratch(self)
    var text = "n\n"
    for index in 0..<500 { text += "\(index)\n" }

    let file = try scratch.write("tall.csv", text)
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    let window = hosted(applet.view, width: 600, height: 300)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }
    window.layoutIfNeeded()
    applet.content.updateEdgeJumps()

    XCTAssertEqual(jumpHidden(applet.content)[.lastRow], false)
    XCTAssertEqual(jumpHidden(applet.content)[.lastColumn], true)

    applet.content.edgeJumps.buttons[.lastRow]?.performClick(nil)
    let table = applet.content.tableView
    XCTAssertTrue(table.rows(in: table.visibleRect).contains(499))

    window.setContentSize(NSSize(width: 600, height: 1_400))
    window.layoutIfNeeded()

    let hid = await eventually { self.jumpHidden(applet.content)[.lastRow] == true }
    XCTAssertTrue(hid, "the row arrows stayed after the pane grew")
  }

  // MARK: Filter and find

  /// Catches a caption, a count, or a match's text that does not reach text contrast on either
  /// flavor. Each accent and each tint is derived from the palette, so both flavors are checked.
  func testTheFilterAndFindColorsReadOnBothPalettes() {
    for palette in [ThemePalette.latte, .mocha] {
      let colors = FilterFindColors(palette)
      let base = palette[.base].nsColor
      let name = "\(palette.flavor)"

      XCTAssertGreaterThanOrEqual(Contrast.ratio(colors.filterAccent, base), 4.5, name)
      XCTAssertGreaterThanOrEqual(Contrast.ratio(colors.findAccent, colors.findStrip), 4.5, name)
      XCTAssertGreaterThanOrEqual(
        Contrast.ratio(colors.inkOnStrongMatch, colors.strongMatch), 4.5, name)
      XCTAssertGreaterThanOrEqual(
        Contrast.ratio(colors.inkOnPaleMatch, colors.paleMatch), 4.5, name)

      let view = DataViewerView(session: TableSession(budget: makeBudget(), sources: .testing()))
      view.apply(palette)

      let count = try? XCTUnwrap(view.findCountLabel.textColor)
      XCTAssertGreaterThanOrEqual(
        Contrast.ratio(count ?? .clear, colors.findStrip), 4.5, "\(name) find count")
    }
  }

  /// Catches a find match whose tint goes blue under the selection, or whose text turns white
  /// on amber. A tinted cell covers the row's blue, so its ink holds under the emphasized style.
  /// The current match is the strong amber and the others the pale one.
  func testAFindMatchKeepsItsAmberAndInkUnderTheSelection() async throws {
    let scratch = try Scratch(self)
    let file = try scratch.write("a.csv", "city\nRome\nRomeo\n")
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    _ = hosted(applet.view)

    applet.apply(.latte)
    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    applet.content.onFind?("rom")
    _ = await eventually { applet.session.matches.count == 2 }

    let colors = applet.content.colors
    let table = applet.content.tableView

    for (row, tint) in [(0, colors.strongMatch), (1, colors.paleMatch)] {
      guard let field = emphasizedField(table, row: row, column: 0),
        let cell = field.superview as? DataCell
      else { return XCTFail("no cell at row \(row)") }

      XCTAssertEqual(cell.tint, tint)
      XCTAssertEqual(field.textColor, cell.tintInk)
      XCTAssertGreaterThanOrEqual(Contrast.ratio(field.textColor ?? .clear, tint), 4.5)
    }
  }

  /// Catches a filter whose matched text is not marked in the rows it keeps, or whose mark
  /// vanishes on the selection. The matched letters carry the underline, ignoring case, in mauve
  /// at rest and in the selection's text color on the emphasized blue. The field shows the count.
  func testTheFilterUnderlinesWhatItMatchedAndCountsTheRows() async throws {
    let scratch = try Scratch(self)
    let file = try scratch.write("a.csv", "city\nOSLO\nLisbon\nRome\n")
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    _ = hosted(applet.view)

    applet.apply(.latte)
    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    applet.session.setFilter("os")
    _ = await eventually { applet.session.visibleCount == 1 }

    XCTAssertEqual(applet.content.filterField.count, "1 of 3 rows")

    let table = applet.content.tableView
    table.layoutSubtreeIfNeeded()

    let cell = try XCTUnwrap(
      table.rowView(atRow: 0, makeIfNecessary: true)?.view(atColumn: 0) as? DataCell)
    XCTAssertEqual(cell.label.stringValue, "OSLO")
    XCTAssertEqual(cell.label.underlines, [NSRange(location: 0, length: 2)])
    XCTAssertEqual(cell.currentUnderlineColor, applet.content.colors.filterUnderline)

    cell.backgroundStyle = .emphasized
    XCTAssertEqual(cell.currentUnderlineColor, .alternateSelectedControlTextColor)

    applet.session.setFilter("")
    _ = await eventually { applet.session.visibleCount == 3 }
    XCTAssertEqual(applet.content.filterField.count, "")
  }

  /// Catches a header whose filter field vanishes or draws over its neighbors in a narrow pane. The
  /// field has no width of its own, so a long file name could take all of it. Down to the smallest
  /// pane, the field keeps room to type, and no part covers another or leaves the pane.
  ///
  /// It reads frames, so it cannot prove how the parts look.
  func testTheFilterFieldKeepsItsRoomInANarrowPane() async throws {
    let scratch = try Scratch(self)
    let names = ["sales.csv", "quarterly-sales-by-region-and-product.csv"]

    for name in names {
      let file = try scratch.write(name, "city\nOslo\nLisbon\nRome\n")
      let applet = DataViewerApplet(
        startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
        sources: .testing())
      let window = hosted(applet.view)

      try applet.replaceSource(with: file, startDirectory: scratch.url.path)
      _ = await eventually { applet.session.phase == .loaded }

      let content = applet.content
      window.makeFirstResponder(content.filterField)

      for width in [800, 400, 350, 260, 200, 400, 800] as [CGFloat] {
        window.setContentSize(NSSize(width: width, height: 400))
        window.layoutIfNeeded()

        let views: [(String, NSView)] = [
          ("name", content.fileNameLabel), ("caption", content.filterCaption),
          ("field", content.filterField), ("open", content.headerOpenButton),
        ]
        let parts = views.filter { !$0.1.isHiddenOrHasHiddenAncestor }
          .map { ($0.0, $0.1.convert($0.1.bounds, to: content)) }
        let frames = parts.map { "\($0.0) \($0.1)" }.joined(separator: ", ")
        let context = "\(name) at \(width): \(frames)"

        XCTAssertEqual(content.bounds.width, width, context)
        XCTAssertNotNil(
          content.filterField.currentEditor(), "resizing took the keyboard, \(context)")
        XCTAssertGreaterThanOrEqual(
          content.filterField.isHiddenOrHasHiddenAncestor ? 0 : content.filterField.frame.width,
          100, context)

        for (index, part) in parts.enumerated() {
          XCTAssertGreaterThanOrEqual(part.1.minX, 0, context)
          XCTAssertLessThanOrEqual(part.1.maxX, width, context)

          for other in parts[(index + 1)...] {
            XCTAssertFalse(
              part.1.insetBy(dx: 0.5, dy: 0.5).intersects(other.1.insetBy(dx: 0.5, dy: 0.5)),
              "\(part.0) and \(other.0) overlap, \(context)")
          }
        }
      }
    }
  }

  /// The width of a short word, such as "Oslo", with the room a caret needs around it.
  private static let shortWordRoom: CGFloat = 40

  private func textRoom(_ field: NSSearchField) -> CGFloat {
    (field.cell as? NSSearchFieldCell)?.searchTextRect(forBounds: field.bounds).width ?? 0
  }

  /// Catches a count that takes the room of the typed text in a narrow pane. There it goes under
  /// the field, inside the pane, and in a wide pane it stays inside the field, where a click on it
  /// still starts editing. The line goes with the filter, and the field keeps its editor throughout.
  ///
  /// It reads frames, so it cannot prove how the parts look or where VoiceOver draws its cursor.
  func testANarrowPanesFilterCountGoesUnderTheField() async throws {
    let scratch = try Scratch(self)
    var text = "city\n"
    for index in 0..<1_234 { text += "Oslo \(index)\n" }

    let file = try scratch.write("sales.csv", text)
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    let window = hosted(applet.view, width: 200)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    let content = applet.content
    let field = content.filterField
    window.makeFirstResponder(field)
    window.layoutIfNeeded()

    let editor = try XCTUnwrap(field.currentEditor())
    let unfilteredHeight = try XCTUnwrap(field.superview).frame.height

    applet.session.setFilter("oslo 1")
    _ = await eventually { !field.count.isEmpty && applet.session.visibleCount < 1_234 }

    for width in [200, 900, 400, 260, 200] as [CGFloat] {
      window.setContentSize(NSSize(width: width, height: 400))
      window.layoutIfNeeded()

      let row = try XCTUnwrap(field.superview)
      let label = field.countLabel
      let labelFrame = label.convert(label.bounds, to: content)
      let fieldFrame = field.convert(field.bounds, to: content)
      let context = "at \(width): count \(labelFrame), field \(fieldFrame)"

      XCTAssertTrue(field.currentEditor() === editor, "the field lost its editor, \(context)")
      XCTAssertGreaterThanOrEqual(textRoom(field), Self.shortWordRoom, context)
      XCTAssertGreaterThanOrEqual(
        editor.superview?.frame.width ?? 0, Self.shortWordRoom, "editor, \(context)")
      XCTAssertTrue(
        row.convert(row.bounds, to: content).insetBy(dx: -0.5, dy: -0.5).contains(labelFrame),
        context)

      if width == 200 {
        XCTAssertGreaterThanOrEqual(labelFrame.minY, fieldFrame.maxY, context)
        XCTAssertEqual(label.toolTip, field.count, context)
      }

      if width == 900 {
        XCTAssertTrue(fieldFrame.contains(labelFrame), context)
        XCTAssertEqual(row.frame.height, field.frame.height, "a count took a line, \(context)")

        let point = NSPoint(x: labelFrame.midX, y: labelFrame.midY)
        let hit = content.hitTest(content.convert(point, to: content.superview))
        XCTAssertTrue(
          hit.map { $0.isDescendant(of: field) && $0 !== label } ?? false,
          "a click on the count lands on \(String(describing: hit)), \(context)")
      }

      var spoken = field.countElement.accessibilityFrameInParentSpace()
      if field.isFlipped { spoken.origin.y = field.bounds.height - spoken.maxY }
      let drawn = field.convert(label.bounds, from: label)
      XCTAssertEqual(spoken.midX, drawn.midX, accuracy: 0.5, context)
      XCTAssertEqual(spoken.midY, drawn.midY, accuracy: 0.5, context)
    }

    applet.session.setFilter("")
    _ = await eventually { field.count.isEmpty }
    window.layoutIfNeeded()

    XCTAssertEqual(field.superview?.frame.height, unfilteredHeight, "an empty count took a line")
    XCTAssertTrue(field.currentEditor() === editor)
  }

  /// Catches a count longer than the pane that draws past its edge, or loses its text. It is cut at
  /// its tail, and VoiceOver and the tooltip keep all of it. A nested table, which has no name and
  /// no Open button, moves its count the same way.
  func testAVeryLongFilterCountIsCutAndKeptWhole() throws {
    let session = TableSession(budget: makeBudget(), sources: .testing())
    let view = DataViewerView(session: session, isNested: true)
    let window = hosted(view, width: 200)
    view.show(.table, filter: "y", sort: nil)
    let field = view.filterField

    let long = "1,234,567 of the first 12,345,678 rows"
    field.widestCount = long
    field.count = long
    window.layoutIfNeeded()
    XCTAssertEqual(view.bounds.width, 200)

    let row = try XCTUnwrap(field.superview)
    let label = field.countLabel
    let labelFrame = label.convert(label.bounds, to: row)
    let context = "count \(labelFrame) in row \(row.bounds)"

    XCTAssertGreaterThanOrEqual(labelFrame.minX, -0.5, context)
    XCTAssertLessThanOrEqual(labelFrame.maxX, row.bounds.width + 0.5, context)
    XCTAssertGreaterThanOrEqual(textRoom(field), Self.shortWordRoom, context)
    XCTAssertGreaterThan(label.fittingSize.width, labelFrame.width, "nothing to cut, \(context)")
    XCTAssertEqual(label.lineBreakMode, .byTruncatingTail)
    XCTAssertEqual(label.toolTip, long)
    XCTAssertEqual(field.countElement.accessibilityValue() as? String, long)
  }

  /// Catches a filter count that forgets the load stopped early. After a budget stop it reads "of
  /// the first N rows", as the status bar does.
  ///
  /// It also catches a count VoiceOver cannot reach, or reaches through a parent that does not list
  /// it. The search field's element is its cell, so the count hangs from the cell and names the cell
  /// as its parent. A parent that does not match looped the UI tests' accessibility snapshot on the
  /// main thread. This test cannot prove that the system walks the tree without looping.
  func testTheFilterCountNamesAStoppedLoadAndIsReachable() async throws {
    let scratch = try Scratch(self)
    var text = "id,v\n"
    for index in 0..<5_000 { text += "\(index),row number \(index)\n" }

    let file = try scratch.write("big.csv", text)
    let applet = DataViewerApplet(
      startDirectory: nil, budget: TableBudget(limit: 40_000, floor: 8_000), pageTarget: 2_000,
      directories: DirectoryResolver.testing(), sources: .testing())
    _ = hosted(applet.view)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .stoppedAtBudget }

    applet.session.setFilter("number 1")
    _ = await eventually { applet.session.visibleCount < applet.session.snapshot.rowCount }

    let loaded = applet.session.snapshot.rowCount.formatted()
    let count = applet.content.filterField.count
    XCTAssertTrue(count.hasSuffix(" of the first \(loaded) rows"), count)

    let field = try XCTUnwrap(applet.content.filterField.cell, "the field has no cell")
    let element = (field.accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
      .first { $0.accessibilityIdentifier() == "data-viewer-filter-count" }
    let reached = try XCTUnwrap(
      element, "the count is not among the field's accessibility children")

    XCTAssertEqual(reached.accessibilityRole(), .staticText)
    XCTAssertEqual(reached.accessibilityValue() as? String, count)
    XCTAssertTrue(
      (reached.accessibilityParent() as AnyObject?) === field,
      "the count names another parent than the field that lists it")
    // The label sits in the row that holds the field, so VoiceOver would reach it there.
    let row = try XCTUnwrap(applet.content.filterField.superview)
    let exposed = NSAccessibility.unignoredChildren(from: row.accessibilityChildren() ?? [])
    XCTAssertFalse(
      exposed.contains {
        (($0 as? NSAccessibilityProtocol)?.accessibilityValue() as? String) == count
      },
      "the count's label shows to VoiceOver a second time")
  }

  /// Catches a find strip whose buttons do nothing. Next and previous step the match, and Done
  /// closes the strip and clears the query. Each control and caption has a label for VoiceOver, and
  /// VoiceOver names Done as the button does.
  func testTheFindStripStepsAndCloses() async throws {
    let scratch = try Scratch(self)
    let file = try scratch.write("a.csv", "city\nRome\nRomeo\n")
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    _ = hosted(applet.view)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    applet.showFind()
    applet.content.onFind?("rom")
    _ = await eventually { applet.session.matches.count == 2 }

    let strip = applet.content.findRow
    XCTAssertFalse(strip.isHidden)
    XCTAssertTrue(strip.nextButton.isEnabled)

    strip.nextButton.performClick(nil)
    XCTAssertEqual(applet.session.currentMatch, 1)

    strip.previousButton.performClick(nil)
    XCTAssertEqual(applet.session.currentMatch, 0)

    let caption = try XCTUnwrap(strip.caption)

    for control in [caption, strip.previousButton, strip.nextButton, strip.doneButton] as [NSView] {
      XCTAssertFalse(control.accessibilityLabel()?.isEmpty ?? true)
    }
    XCTAssertEqual(applet.content.filterCaption.accessibilityLabel(), "Filter")
    XCTAssertEqual(strip.doneButton.accessibilityLabel(), "Done")

    strip.doneButton.performClick(nil)
    XCTAssertTrue(strip.isHidden)
    XCTAssertEqual(applet.session.findQuery, "")
  }

  /// A control's alignment rect in the content, which counts from the top.
  private func alignmentFrame(_ view: NSView, in content: NSView) -> NSRect {
    content.convert(view.alignmentRect(forFrame: view.frame), from: view.superview)
  }

  private func assertTwoLines(
    _ content: DataViewerView, _ what: String, file: StaticString = #filePath, line: UInt = #line
  ) {
    let strip = content.findRow
    let bar = alignmentFrame(strip, in: content).insetBy(dx: -0.5, dy: -0.5)
    let field = alignmentFrame(strip.field, in: content)

    XCTAssertGreaterThanOrEqual(field.width, 100, "field \(what)", file: file, line: line)
    XCTAssertTrue(bar.contains(field), "field \(field) \(what)", file: file, line: line)

    for button in [strip.previousButton, strip.nextButton, strip.doneButton] {
      let frame = alignmentFrame(button, in: content)

      XCTAssertGreaterThanOrEqual(
        frame.width, button.intrinsicContentSize.width - 0.5, what, file: file, line: line)
      XCTAssertGreaterThanOrEqual(frame.minY, field.maxY, what, file: file, line: line)
      XCTAssertTrue(bar.contains(frame), "button \(frame) \(what)", file: file, line: line)
    }

    let count = alignmentFrame(strip.countLabel, in: content)

    XCTAssertGreaterThanOrEqual(count.minY, field.maxY, what, file: file, line: line)
    XCTAssertTrue(bar.contains(count), "count \(count) \(what)", file: file, line: line)
  }

  private func assertOneLine(
    _ content: DataViewerView, _ what: String, file: StaticString = #filePath, line: UInt = #line
  ) {
    let strip = content.findRow
    let field = alignmentFrame(strip.field, in: content)

    XCTAssertEqual(strip.frame.height, 24, accuracy: 0.5, what, file: file, line: line)
    XCTAssertGreaterThanOrEqual(field.width, 160, what, file: file, line: line)

    for button in [strip.previousButton, strip.nextButton, strip.doneButton] {
      XCTAssertEqual(
        alignmentFrame(button, in: content).midY, field.midY, accuracy: 1, what, file: file,
        line: line)
    }
  }

  /// Catches a find strip whose field shrinks to nothing in a narrow pane, a shape that does not
  /// follow a resize with find open, and a switch that takes the keyboard from the field. A count
  /// too long for its line is cut and kept whole for VoiceOver and the tooltip.
  ///
  /// It reads frames, so it cannot prove how the strip looks.
  func testANarrowPanesFindStripTakesTwoLines() async throws {
    let scratch = try Scratch(self)
    var text = "city\n"
    for index in 0..<1_234 { text += "Oslo \(index)\n" }

    let file = try scratch.write("sales.csv", text)
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    let window = hosted(applet.view, width: 200)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    let content = applet.content
    let strip = content.findRow

    applet.showFind()
    content.onFind?("oslo")
    _ = await eventually { applet.session.matches.count == 1_234 }
    window.layoutIfNeeded()

    let editor = try XCTUnwrap(strip.field.currentEditor())

    // The strip is 16 points narrower than the content.
    for width in [200, 900, 564, 580, 400, 260, 200, 900] as [CGFloat] {
      window.setContentSize(NSSize(width: width, height: 400))
      window.layoutIfNeeded()

      let context = "at \(width), strip \(strip.frame.width)"

      XCTAssertEqual(content.bounds.width, width, context)
      XCTAssertTrue(strip.field.currentEditor() === editor, "the keyboard left \(context)")

      if width < 572 {
        assertTwoLines(content, context)
      } else {
        assertOneLine(content, context)
      }
    }

    window.setContentSize(NSSize(width: 200, height: 400))
    window.layoutIfNeeded()

    let status = strip.countLabel.stringValue

    XCTAssertLessThan(strip.countLabel.frame.width, strip.countLabel.intrinsicContentSize.width)
    XCTAssertEqual(strip.countLabel.toolTip, status)
    XCTAssertEqual(strip.countLabel.accessibilityValue() as? String, status)

    strip.doneButton.performClick(nil)
    applet.showFind()
    window.layoutIfNeeded()
    assertTwoLines(content, "opened again in a narrow pane")

    // A nested table's popover is wide enough for one line.
    let nested = DataViewerView(
      session: TableSession(budget: makeBudget(), sources: .testing()), isNested: true)
    let popover = hosted(nested, width: 640)

    nested.show(.table, filter: "", sort: nil)
    nested.showFind()
    popover.layoutIfNeeded()
    assertOneLine(nested, "nested")
  }

  /// Catches a short pane that gives up a field for the table. The table area gives way instead, so
  /// the filter field and the find field stay whole and inside the pane, and what falls below the
  /// pane's edge is not drawn over its neighbor. The buttons may fall below that edge.
  func testAShortNarrowPaneKeepsTheFilterAndTheQueryWhole() async throws {
    let scratch = try Scratch(self)
    let file = try scratch.write("sales.csv", "city\nOslo\nLisbon\nRome\n")
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    let window = hosted(applet.view)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    let content = applet.content
    let strip = content.findRow

    window.setContentSize(NSSize(width: 196, height: 96))
    window.layoutIfNeeded()
    applet.showFind()
    content.onFind?("o")
    _ = await eventually { !applet.session.matches.isEmpty }
    window.layoutIfNeeded()

    let editor = try XCTUnwrap(strip.field.currentEditor())

    for size in [(196, 96), (300, 96), (800, 400), (196, 96)] as [(CGFloat, CGFloat)] {
      window.setContentSize(NSSize(width: size.0, height: size.1))
      window.layoutIfNeeded()

      let context = "at \(size.0) by \(size.1)"

      XCTAssertEqual(content.bounds.size, NSSize(width: size.0, height: size.1), context)
      XCTAssertTrue(strip.field.currentEditor() === editor, "the keyboard left \(context)")

      for (name, view) in [
        ("filter", content.filterField as NSView), ("find", strip.field),
        ("open", content.headerOpenButton),
      ] {
        let frame = alignmentFrame(view, in: content)

        XCTAssertGreaterThanOrEqual(
          frame.height, view.intrinsicContentSize.height - 0.5, "\(name) \(context)")
        XCTAssertTrue(
          content.bounds.insetBy(dx: -0.5, dy: -0.5).contains(frame),
          "\(name) at \(frame) \(context)")
      }
    }

    XCTAssertTrue(content.clipsToBounds, "the strip can draw over what is below the pane")

    window.setContentSize(NSSize(width: 800, height: 400))
    window.layoutIfNeeded()

    let scroll = try XCTUnwrap(content.tableView.enclosingScrollView)

    XCTAssertEqual(scroll.frame.maxY, content.bounds.maxY, accuracy: 0.5)
  }

  /// Asserts that both fields are whole and inside the pane.
  private func assertFieldsWhole(
    _ content: DataViewerView, _ what: String, file: StaticString = #filePath, line: UInt = #line
  ) {
    for (name, view) in [
      ("filter", content.filterField as NSView), ("find", content.findRow.field),
    ] {
      let frame = alignmentFrame(view, in: content)

      XCTAssertGreaterThanOrEqual(
        frame.height, view.intrinsicContentSize.height - 0.5, "\(name) \(what)", file: file,
        line: line)
      XCTAssertTrue(
        content.bounds.insetBy(dx: -0.5, dy: -0.5).contains(frame), "\(name) at \(frame) \(what)",
        file: file, line: line)
    }
  }

  /// Runs the layout passes that each change of shape asks of the next.
  private func settle(_ window: NSWindow) {
    for _ in 0..<4 { window.layoutIfNeeded() }
  }

  /// Whether VoiceOver and the UI tests find the filter's row count.
  private func listsCount(_ field: FilterField) -> Bool {
    let children = (field.cell as? NSSearchFieldCell)?.accessibilityChildren() ?? []

    return children.contains { $0 as AnyObject === field.countElement }
  }

  /// Catches a filter count on its own line that pushes the find field past a short pane's edge.
  /// While find is open and the field would be cut, the line goes, from VoiceOver too, and it comes
  /// back when the pane grows. With find closed the line stays.
  ///
  /// It reads frames, so it cannot prove how the parts look.
  func testAShortPaneHidesTheFilterCountLineToKeepTheFindField() async throws {
    let scratch = try Scratch(self)
    var text = "city\n"
    for index in 0..<1_234 { text += "Oslo \(index)\n" }

    let file = try scratch.write("sales.csv", text)
    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    let window = hosted(applet.view, width: 196, height: 96)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    let content = applet.content
    let filter = content.filterField

    applet.session.setFilter("o")
    _ = await eventually { !filter.count.isEmpty }
    settle(window)

    XCTAssertTrue(filter.isCountBelow, "the count has no line of its own to give up")
    XCTAssertFalse(filter.countLabel.isHidden, "the line went with find closed")
    XCTAssertTrue(listsCount(filter))

    applet.showFind()
    settle(window)

    let editor = try XCTUnwrap(content.findRow.field.currentEditor())

    for size in [(196, 96), (196, 400), (196, 96), (800, 400), (196, 96)] as [(CGFloat, CGFloat)] {
      window.setContentSize(NSSize(width: size.0, height: size.1))
      settle(window)

      let context = "at \(size.0) by \(size.1)"
      let short = size.1 == 96

      XCTAssertEqual(content.bounds.size, NSSize(width: size.0, height: size.1), context)
      XCTAssertTrue(
        content.findRow.field.currentEditor() === editor, "the keyboard left \(context)")
      XCTAssertEqual(filter.countLabel.isHidden, short, context)
      XCTAssertEqual(listsCount(filter), !short, context)
      assertFieldsWhole(content, context)
    }

    applet.content.hideFind()
    settle(window)

    XCTAssertFalse(filter.countLabel.isHidden, "closing find left the line hidden")
    XCTAssertTrue(listsCount(filter))
  }

  /// Catches a workbook's sheet picker that pushes the find field past a short pane's edge, alone or
  /// with the filter's count line. While the field would be cut, the picker goes and the sheet
  /// shown stays. It comes back when the pane grows or find closes, and a focused picker that goes
  /// does not keep the keyboard.
  ///
  /// It reads frames, so it cannot prove how the parts look.
  func testAShortPaneHidesTheSheetPickerToKeepTheFindField() async throws {
    let scratch = try Scratch(self)
    let file = scratch.url.appendingPathComponent("book.xlsx")

    try makeWorkbook([
      (name: "Sales", rows: [["region"]] + Array(repeating: ["east"], count: 1_234)),
      (name: "Costs", rows: [["item"], ["rent"]]),
    ]).write(to: file)

    let applet = DataViewerApplet(
      startDirectory: nil, budget: makeBudget(), directories: DirectoryResolver.testing(),
      sources: .testing())
    let window = hosted(applet.view, width: 196, height: 96)

    try applet.replaceSource(with: file, startDirectory: scratch.url.path)
    _ = await eventually { applet.session.phase == .loaded }

    let content = applet.content
    let picker = content.sheetPicker

    applet.showFind()
    settle(window)

    XCTAssertTrue(picker.isHidden, "the picker stayed with no filter")
    assertFieldsWhole(content, "with no filter")

    applet.session.setFilter("e")
    _ = await eventually { !content.filterField.count.isEmpty }
    settle(window)

    for size in [(196, 96), (196, 400), (196, 96), (800, 400), (196, 96)] as [(CGFloat, CGFloat)] {
      window.setContentSize(NSSize(width: size.0, height: size.1))
      settle(window)

      let context = "at \(size.0) by \(size.1)"
      let short = size.1 == 96

      XCTAssertEqual(content.bounds.size, NSSize(width: size.0, height: size.1), context)
      XCTAssertEqual(picker.isHidden, short, context)
      XCTAssertEqual(content.filterField.countLabel.isHidden, short, context)
      XCTAssertEqual(applet.session.selectedSheet, "Sales", context)
      XCTAssertEqual(picker.titleOfSelectedItem, "Sales", context)
      assertFieldsWhole(content, context)
    }

    content.hideFind()
    settle(window)

    XCTAssertFalse(picker.isHidden, "closing find left the picker hidden")

    window.setContentSize(NSSize(width: 196, height: 400))
    applet.showFind()
    settle(window)
    XCTAssertTrue(window.makeFirstResponder(picker))

    window.setContentSize(NSSize(width: 196, height: 96))
    settle(window)

    XCTAssertTrue(picker.isHidden)
    XCTAssertFalse(window.firstResponder === picker, "a hidden picker kept the keyboard")
  }

  // MARK: Color math

  private static func resolved(_ color: NSColor, in view: NSView) -> NSColor {
    var result = color

    view.effectiveAppearance.performAsCurrentDrawingAppearance {
      result = color.usingColorSpace(.sRGB) ?? color
    }

    return result
  }

  /// The WCAG contrast ratio of two opaque colors. A translucent foreground is blended over the
  /// background first.
  static func contrast(_ foreground: NSColor, _ background: NSColor) -> Double {
    let alpha = Double(foreground.alphaComponent)

    func channel(_ value: CGFloat, _ under: CGFloat) -> Double {
      let blended = alpha * Double(value) + (1 - alpha) * Double(under)

      return blended <= 0.03928 ? blended / 12.92 : pow((blended + 0.055) / 1.055, 2.4)
    }

    func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
      0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    let front = luminance(
      channel(foreground.redComponent, background.redComponent),
      channel(foreground.greenComponent, background.greenComponent),
      channel(foreground.blueComponent, background.blueComponent))

    let back = luminance(
      channel(background.redComponent, background.redComponent),
      channel(background.greenComponent, background.greenComponent),
      channel(background.blueComponent, background.blueComponent))

    return (max(front, back) + 0.05) / (min(front, back) + 0.05)
  }
}
