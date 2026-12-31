import CJanet
import Foundation
import RepoFiles
import XCTest

@testable import ScriptRuntime

/// The function tables in `docs/scripting.md` against the three modules a script imports. It holds
/// the names only, and cannot prove what a row says a function needs, takes, or answers.
final class ScriptFunctionDocsTests: XCTestCase {
  private func docs() throws -> String {
    try String(contentsOf: RepoFile.file("docs/scripting.md"), encoding: .utf8)
  }

  /// The table lines under the `##` heading `title`, up to the next `##` heading.
  private func rows(under title: String, in docs: String) throws -> [Substring] {
    let start = try XCTUnwrap(docs.range(of: "\n## \(title)\n"), "no section \(title)")
    let rest = docs[start.upperBound...]
    let section = rest[..<(rest.range(of: "\n## ")?.lowerBound ?? rest.endIndex)]

    return section.split(separator: "\n").filter {
      $0.drop(while: { $0 == " " }).hasPrefix("|")
    }
  }

  /// Catches a function of the `uniterm` module with no row, a row that names none, and a function
  /// with two rows.
  func testEveryFunctionOfTheUnitermModuleHasOneRow() throws {
    let documented = try rows(under: "The Functions", in: docs()).dropFirst(2).map {
      String($0.split(separator: "|")[0].filter { $0 != " " && $0 != "`" })
    }
    let module = ScriptLint.moduleFunctions()

    XCTAssertEqual(Set(module).subtracting(documented), [], "functions with no row")
    XCTAssertEqual(Set(documented).subtracting(module), [], "rows that name no function")
    XCTAssertEqual(documented.count, Set(documented).count, "a function has two rows")
  }

  /// Catches a browser helper that no table of the browser's two sections calls, and a table that
  /// calls a helper the module does not list.
  func testEveryBrowserHelperIsInATableOfTheBrowserSections() throws {
    let docs = try docs()

    try assertTablesCall(
      module: "browser", functions: names(uniterm_janet_browser_function),
      rows: rows(under: "Browser", in: docs) + rows(under: "Browser Direct Methods", in: docs))
  }

  /// Catches the same for the canvas's helpers.
  func testEveryCanvasHelperIsInATableOfTheCanvasSection() throws {
    try assertTablesCall(
      module: "canvas", functions: names(uniterm_janet_canvas_function),
      rows: rows(under: "Canvas Diagrams", in: docs()))
  }

  /// The tables are checked against the name lists in C, which are what registration copies into
  /// each module. This catches a list that differs from what a script that imports the module sees:
  /// a function put there some other way, which no table would have to hold, or a listed name with
  /// no definition, which registration skips without an error.
  func testTheNameListsAreWhatAScriptImports() {
    assertImports(module: "browser", functions: names(uniterm_janet_browser_function))
    assertImports(module: "canvas", functions: names(uniterm_janet_canvas_function))
  }

  private func names(_ function: (Int) -> UnsafePointer<CChar>?) -> [String] {
    var names: [String] = []

    while let name = function(names.count) {
      names.append(String(cString: name))
    }

    return names
  }

  private func assertTablesCall(
    module: String, functions: [String], rows: [Substring], file: StaticString = #filePath,
    line: UInt = #line
  ) throws {
    let call = try Regex("\\(\(module)/([a-z0-9-]+)[ )]", as: (Substring, Substring).self)
    let documented = Set(rows.flatMap { $0.matches(of: call).map { String($0.output.1) } })

    XCTAssertEqual(
      Set(functions).subtracting(documented), [], "functions in no table", file: file, line: line)
    XCTAssertEqual(
      documented.subtracting(functions), [], "tables call functions that do not exist", file: file,
      line: line)
  }

  private func assertImports(
    module: String, functions: [String], file: StaticString = #filePath, line: UInt = #line
  ) {
    let listed = functions.map { "\"\($0)\"" }.joined(separator: " ")
    let source = Array(
      """
      (import uniterm/\(module))
      (def exports
        (seq [name :in (all-bindings (curenv) true)
              :when (string/has-prefix? "\(module)/" name)]
          (string/slice name (length "\(module)/"))))
      (def listed [\(listed)])
      (def unlisted (sorted (filter |(not (index-of $ listed)) exports)))
      (def undefined (sorted (filter |(not (index-of $ exports)) listed)))
      (assert (not (empty? exports)) "the module exports nothing")
      (assert (and (empty? unlisted) (empty? undefined))
              (string "imported and not listed: " (string/join unlisted " ")
                      ". Listed and not imported: " (string/join undefined " ")))
      """.utf8)
    var failure = uniterm_script_failure()
    var shim = uniterm_host(userdata: nil, post_status: nil, call: nil)

    let status = source.withUnsafeBufferPointer {
      uniterm_janet_run(
        &shim, "function-docs", $0.baseAddress, $0.count, uniterm_janet_default_sandbox, nil, 0,
        &failure)
    }

    let text = withUnsafeBytes(of: failure.message) {
      String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
    }

    XCTAssertEqual(status, UNITERM_SCRIPT_OK, text, file: file, line: line)
  }
}
