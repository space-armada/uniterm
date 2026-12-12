import XCTest

@testable import BrowserModel

/// The queue's windowed judgment of a file past the read bound. The bytes are small and held in
/// memory, since the judgment does not depend on the size that sent a file to it. Each case runs at
/// several window sizes, so every check also holds where a window boundary splits a token.
final class HSTSWholeScanTests: XCTestCase {
  private static let windows = [1, 2, 7, HSTSWholeScan.window]

  private func outcome(_ reading: HSTSFile.Reading) -> String {
    switch reading {
    case .setAside: "aside"
    case .newer: "untouched"
    case .missing, .readable, .undecided, .failed: "other"
    }
  }

  /// Judges `bytes` read in windows of `window`. After the first read, the file is cut to `cut`
  /// bytes when one is given, as a writer shrinking it in place would.
  private func judge(_ bytes: [UInt8], window: Int, cut: Int? = nil) throws -> String {
    var file = bytes
    var reads = 0

    let reading = try HSTSFile.judgeWhole(window: window) { offset, count in
      reads += 1

      defer {
        if reads == 1, let cut { file = Array(file.prefix(cut)) }
      }

      guard offset < file.count else { return [] }

      return Array(file[offset..<min(file.count, offset + count)])
    }

    return outcome(reading)
  }

  /// Catches the windowed scan judging a past-bound file by other rules than a file within the
  /// bound, or missing a fault it claims to check. Only a newer whole-number version, named once at
  /// the top of a well-formed object, stays untouched. Every structural fault the scan checks sends
  /// the file aside, and so do versions 1 and 2, since this build reads no entries past the bound.
  func testOnlyAWellFormedObjectWithANewerVersionStaysUntouched() throws {
    let untouched = [
      #"{"list":{},"version":3}"#, #"{"version":3,"list":{}}"#, #"{"pad":1,"version":40}"#,
      #"{"version":99999999999999999999999}"#, " { \"version\" : 3 , \"list\" : { } } \n",
      #"{"list":{"a":"}]\"{"},"x":[1,{"y":"]"}],"z":"\\","version":3}"#,
      "{\"\\u0076ersion\":3}", #"{"\#(String(repeating: "k", count: 100))":1,"version":3}"#,
      #"{"version":\#(String(repeating: "9", count: 40))}"#,
    ]

    let aside = [
      #"{"list":{}}"#, #"{"list":{},"version":0}"#, #"{"list":{},"version":-3}"#,
      #"{"list":{},"version":3.5}"#, #"{"list":{},"version":"3"}"#, #"{"list":{},"version":1}"#,
      #"{"list":{},"version":2}"#, #"{"version":{}}"#, #"{"version":[3]}"#,
      #"{"list":{},"version":3}x"#, #"{"list":{},"version":3}{}"#, #"{"list":{"#, "not json",
      "", "[]", #"{"version":3,"version":3}"#, #"{"list":{},"list":{},"version":3}"#,
      #"{"version" 3}"#, #"{"a":1 "version":3}"#, #"{version:3}"#, #"{"version":}"#,
      #"{"version":3]}"#, #"{"version":3,}"#, #"{"\q":1,"version":3}"#, #"{"version":3,"a":"x}"#,
      #"{"version":0\#(String(repeating: "9", count: 40))}"#,
      #"{"version":\#(String(repeating: "9", count: 40))e1}"#,
    ]

    for window in Self.windows {
      for text in untouched {
        XCTAssertEqual(
          try judge(Array(text.utf8), window: window), "untouched", "\(window): \(text)")
      }

      for text in aside {
        XCTAssertEqual(try judge(Array(text.utf8), window: window), "aside", "\(window): \(text)")
      }
    }
  }

  /// Catches a scan that crashes, or judges bytes the file no longer holds, when a writer cuts the
  /// file short in place between two windows. Each cut is judged as the shorter file would be.
  func testAFileCutShortBetweenWindowsIsJudgedAsTheShorterFile() throws {
    let bytes = Array(#"{"list":{"entries":[]},"pad":"pppppppp","version":3}"#.utf8)
    let window = 8

    for cut in window..<bytes.count {
      XCTAssertEqual(
        try judge(bytes, window: window, cut: cut),
        try judge(Array(bytes.prefix(cut)), window: window), "cut at \(cut)")
    }

    XCTAssertEqual(try judge(bytes, window: window, cut: bytes.count), "untouched")
  }

  /// Catches a token past its capture limit judged wrong. A 128 KiB key is never decoded, so the
  /// newer version after it still counts. A `version` of 128 KiB of digits is newer than any
  /// build, as a number past `Int` is within the bound.
  func testTokensPastTheCaptureLimitAreJudgedAsWithinTheBound() throws {
    let key = String(repeating: "k", count: 128 << 10)
    let digits = String(repeating: "9", count: 128 << 10)

    XCTAssertEqual(
      try judge(Array(#"{"\#(key)":1,"version":3}"#.utf8), window: HSTSWholeScan.window),
      "untouched")
    XCTAssertEqual(
      try judge(Array(#"{"list":{},"version":\#(digits)}"#.utf8), window: HSTSWholeScan.window),
      "untouched")
  }

  /// Catches a scan that stops at its first window. The version sits 200 KiB in, past several
  /// windows, and is found.
  func testANewerVersionInALaterWindowIsFound() throws {
    let pad = String(repeating: "p", count: 200 << 10)
    let bytes = Array(#"{"list":{"pad":"\#(pad)"},"version":3}"#.utf8)

    XCTAssertEqual(try judge(bytes, window: HSTSWholeScan.window), "untouched")
  }

  /// Catches a failed read judged as the end of the file. It throws, so the file stays untouched.
  func testAFailedReadThrows() {
    struct ReadFailed: Error {}

    let bytes = Array(#"{"list":{},"version":3}"#.utf8)

    XCTAssertThrowsError(
      try HSTSFile.judgeWhole(window: 4) { offset, count in
        guard offset == 0 else { throw ReadFailed() }

        return Array(bytes[0..<count])
      })
  }
}
