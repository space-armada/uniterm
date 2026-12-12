import AppletKit
import Foundation
import PaneModel
import XCTest

@testable import LayoutKit

/// A pane's control and a group's controller record are each one entry, read in full or kept
/// unread, and written back as the exact bytes the file had. Each fixture spells its entry with odd
/// spacing and key order, so a writer that re-encodes what it read cannot pass.
final class LayoutHeldEntryCodecTests: XCTestCase {
  private func file(control: String? = nil, record: String? = nil) -> Data {
    let pane =
      #"{"kind":"pane","id":1,\#(control.map { #""control":\#($0),"# } ?? "")"applet":{"type":"fake","version":1,"payload":"p"}}"#
    let tree =
      record.map {
        #"{"kind":"group","id":3,"source":1,"members":[1],"controller":\#($0),"node":\#(pane)}"#
      } ?? pane

    return Data(
      #"{"version":6,"windows":[{"frame":{"x":0,"y":0,"width":900,"height":600},"highWaterMark":9,"tree":\#(tree)}]}"#
        .utf8)
  }

  private func written(_ data: Data) throws -> String {
    String(decoding: try LayoutCodec.encode(try LayoutCodec.decode(data)), as: UTF8.self)
  }

  /// The fixture's tree read as some other node, which fails the test that asked.
  private struct UnexpectedNode: Error {}

  private func control(in data: Data) throws -> SavedPaneControl {
    var node = try LayoutCodec.decode(data).windows[0].tree

    if case .group(_, _, _, _, let inner) = node { node = inner }

    guard case .pane(_, _, let control) = node else {
      XCTFail("the tree did not read as a pane: \(node)")
      throw UnexpectedNode()
    }

    return control
  }

  private func record(in data: Data) throws -> SavedGroupRecord? {
    let node = try LayoutCodec.decode(data).windows[0].tree

    guard case .group(_, _, _, let record, _) = node else {
      XCTFail("the tree did not read as a group: \(node)")
      throw UnexpectedNode()
    }

    return record
  }

  // MARK: Controls

  /// Catches a readable control that is read in part, or rewritten in this build's spelling. The
  /// control reads in full and its bytes come back unchanged.
  func testAReadableControlReadsInFullAndIsWrittenBackByteForByte() throws {
    let text =
      #"{ "exec" : {"directory":"/synthetic", "environmentKeys":["TOKEN"], "argv":["/bin/echo","x"], "package" : "/synthetic/pkg"}, "access":"remote-controlled", "driver" : "exec" }"#
    let data = file(control: text)
    let control = try control(in: data)

    XCTAssertTrue(control.isReadable)
    XCTAssertEqual(control.access, .remoteControlled)
    XCTAssertEqual(control.driver, .exec)
    XCTAssertEqual(control.exec?.package, "/synthetic/pkg")
    XCTAssertEqual(control.exec?.environmentKeys, ["TOKEN"])
    XCTAssertTrue(try written(data).contains(#""control":\#(text),"#))
  }

  /// Catches an unread control that grants a mode or names a program, and one a save drops. Each
  /// reads as disconnected with no declaration, and comes back byte for byte.
  func testAControlThisBuildCannotReadIsInertAndWrittenBack() throws {
    let unread = [
      #"{"access" : "synthetic-future-mode"}"#,
      #"{"driver":"none"}"#,
      #"{"access":"remote-controlled", "driver":"synthetic-future-driver"}"#,
      #"{"access":"remote-controlled", "driver":7}"#,
      #"{"access":"remote-controlled","driver":"none", "later":1}"#,
      #"{"access":"disconnected","driver":"exec"}"#,
      #"{"access":"disconnected","driver":"exec","exec":{"argv":["/bin/x"], "limit":5}}"#,
      #"{"access":"disconnected","driver":"exec","exec":{"argv":["relative"]}}"#,
      #"{"access":"remote-controlled","exec":"/bin/x"}"#,
      #"[ "remote-controlled" ]"#,
      #""remote-controlled""#,
    ]

    for text in unread {
      let data = file(control: text)
      let control = try control(in: data)

      XCTAssertFalse(control.isReadable, text)
      XCTAssertEqual(control.access, .disconnected, text)
      XCTAssertEqual(control.driver, .none, text)
      XCTAssertNil(control.exec, text)
      XCTAssertTrue(try written(data).contains(#""control":\#(text),"#), text)
    }
  }

  // MARK: Records

  /// Catches a record that is dropped or rewritten. A readable record, one this build's selector
  /// would refuse, and one it cannot read at all each come back byte for byte. Only a record of the
  /// expected shape reads its fields.
  func testAGroupRecordIsWrittenBackByteForByte() throws {
    let digest = String(repeating: "c", count: 64)
    let readable = #"{ "id":"x.y", "value":"\#(digest)", "kind":"identity", "artifact":"package" }"#

    XCTAssertEqual(try record(in: file(record: readable))?.id, "x.y")
    XCTAssertEqual(try record(in: file(record: readable))?.isReadable, true)

    for text in [
      readable,
      #"{"artifact":"file","kind":"version","value":"short"}"#,
      #"{"artifact":"file","kind":"version","value":"\#(digest)", "later":1}"#,
      #"{"artifact":"file","kind":"version"}"#,
      #"{"artifact":1,"kind":"version","value":"a"}"#,
      #"{"artifact":"file","kind":"version","id":3,"value":"a"}"#,
      #"[ ]"#,
      #""x""#,
    ] {
      XCTAssertNotNil(try record(in: file(record: text)), text)
      XCTAssertTrue(
        try written(file(record: text)).contains(#""controller":\#(text),"node""#), text)
    }
  }
}
