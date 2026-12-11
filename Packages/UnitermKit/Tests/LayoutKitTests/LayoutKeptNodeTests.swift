import AppletKit
import Foundation
import PaneModel
import XCTest

@testable import LayoutKit

/// The reader keeps a node, a group, or a window it cannot read as its exact bytes, and the writer
/// puts those bytes back in their slot. Every other window and pane still reads.
final class LayoutKeptNodeTests: XCTestCase {
  private let frame = #""frame":{"x":0,"y":0,"width":900,"height":600}"#

  private func pane(_ id: Int, _ title: String = "p") -> String {
    #"{"kind":"pane","id":\#(id),"applet":{"type":"fake","version":1,"payload":"\#(title)"}}"#
  }

  private func window(_ tree: String, extra: String = "") -> String {
    #"{\#(frame),\#(extra)"highWaterMark":9,"tree":\#(tree)}"#
  }

  private func file(_ windows: [String], version: Int = LayoutCodec.currentVersion) -> Data {
    Data(#"{"version":\#(version),"windows":[\#(windows.joined(separator: ","))]}"#.utf8)
  }

  private func written(_ data: Data) throws -> String {
    String(decoding: try LayoutCodec.encode(try LayoutCodec.decode(data)), as: UTF8.self)
  }

  // MARK: One node costs only itself

  /// Catches an unknown kind that costs the whole file. The node sits beside a readable pane, and a
  /// second window holds only readable panes. Both windows and the sibling pane must read, and the
  /// node's bytes must come back in its slot.
  func testANodeOfAnUnknownKindCostsOnlyThatNode() throws {
    let future = #"{"kind":"tabs","id":2,"tabs":[ {"n":12345678901234567890} ]}"#
    let tree =
      #"{"kind":"split","id":3,"axis":"row","children":[{"weight":0.5,"node":\#(pane(1))},{"weight":0.5,"node":\#(future)}]}"#
    let data = file([window(tree), window(pane(1, "other"))])

    let layout = try LayoutCodec.decode(data)

    XCTAssertEqual(layout.windows.count, 2)
    XCTAssertEqual(layout.windows[0].tree.paneIDs, [NodeID(rawValue: 1)])
    XCTAssertEqual(layout.windows[1].tree.paneIDs, [NodeID(rawValue: 1)])
    let text = try written(data)
    XCTAssertTrue(text.contains(#""node":\#(future)}"#), text)
  }

  /// Catches a node with no valid ID, and a split with a bad child, that each cost the file.
  func testANodeWithNoValidIDOrASplitWithABadChildCostsOnlyThatNode() throws {
    let cases = [
      #"{"kind":"pane","id":0,"applet":{"type":"fake","version":1,"payload":"x"}}"#,
      #"{"kind":"pane","applet":{"type":"fake","version":1,"payload":"x"}}"#,
      #"{"kind":"pane","id":"2","applet":{"type":"fake","version":1,"payload":"x"}}"#,
      #"{"kind":"split","id":2,"axis":"row","children":[{"weight":1,"node":\#(pane(4))},7]}"#,
      #"{"kind":"split","id":2,"axis":"row","children":[{"weight":1,"node":\#(pane(4))}]}"#,
      #"{"kind":"split","id":2,"axis":"diagonal","children":[{"weight":1,"node":\#(pane(4))},{"weight":1,"node":\#(pane(5))}]}"#,
      #"{"kind":"group","id":2,"members":"all","node":\#(pane(4))}"#,
      #"{"kind":"pane","id":2}"#,
      #"[1,2]"#,
    ]

    for bad in cases {
      let tree =
        #"{"kind":"split","id":3,"axis":"column","children":[{"weight":1,"node":\#(pane(1))},{"weight":1,"node":\#(bad)}]}"#
      let data = file([window(tree)])

      let layout = try LayoutCodec.decode(data)

      XCTAssertEqual(layout.windows.count, 1, bad)
      XCTAssertEqual(layout.windows[0].tree.paneIDs, [NodeID(rawValue: 1)], bad)
      XCTAssertTrue(try written(data).contains(#""node":\#(bad)}"#), bad)
    }
  }

  /// Catches a repeated ID that costs the file, or the earlier node. Only the later one is kept.
  func testARepeatedIDCostsOnlyTheLaterNode() throws {
    let later = pane(1, "later")
    let tree =
      #"{"kind":"split","id":3,"axis":"row","children":[{"weight":1,"node":\#(pane(1, "first"))},{"weight":1,"node":\#(later)}]}"#
    let data = file([window(tree)])

    let layout = try LayoutCodec.decode(data)

    guard case .split(_, _, let children) = layout.windows[0].tree,
      case .pane(let id, let applet, _) = children[0].node
    else { return XCTFail("expected a split whose first child is a pane") }

    XCTAssertEqual(id, NodeID(rawValue: 1))
    XCTAssertEqual(applet.payload, .string("first"))
    XCTAssertTrue(try written(data).contains(#""node":\#(later)}"#))
  }

  /// Catches IDs inside kept bytes that count as taken for the rest of the tree. A readable pane
  /// would then pay for bytes this build does not read. The later pane keeps ID 1, the kept node
  /// comes back byte for byte, and the file keeps its duplicate.
  func testARepeatedIDWhoseEarlierHolderIsKeptCostsNothing() throws {
    let kept = #"{"kind":"future","id":1}"#
    let tree =
      #"{"kind":"split","id":3,"axis":"row","children":[{"weight":1,"node":\#(kept)},{"weight":1,"node":\#(pane(1, "later"))}]}"#
    let data = file([window(tree)])

    let layout = try LayoutCodec.decode(data)

    guard case .split(_, _, let children) = layout.windows[0].tree, case .kept = children[0].node,
      case .pane(let id, let applet, _) = children[1].node
    else { return XCTFail("expected a kept node, then a readable pane") }

    XCTAssertEqual(id, NodeID(rawValue: 1))
    XCTAssertEqual(applet.payload, .string("later"))

    let text = try written(data)
    XCTAssertTrue(text.contains(#""node":\#(kept)},{"#), text)
    XCTAssertTrue(text.contains(#""node":\#(pane(1, "later"))}]"#), text)
  }

  /// Catches an unreadable root that costs the window. The root becomes one kept node, the window
  /// still reads, and the next window reads as usual.
  func testAnUnreadableRootCostsOnlyAStandInPane() throws {
    let root = #"{"kind":"future","id":1}"#
    let data = file([window(root), window(pane(1))])

    let layout = try LayoutCodec.decode(data)

    XCTAssertEqual(layout.windows.count, 2)
    XCTAssertTrue(layout.windows[0].tree.paneIDs.isEmpty)
    XCTAssertTrue(try written(data).contains(#""tree":\#(root)}"#))
  }

  /// Catches a member this build does not know being dropped from a pane, a split, or a group,
  /// and one on a split's child entry. Each node is kept whole, so the member comes back.
  func testAnUnknownMemberOnANodeOrAChildEntryKeepsThatNode() throws {
    let cases = [
      #"{"kind":"pane","id":2,"pinned":true,"applet":{"type":"fake","version":1,"payload":"x"}}"#,
      #"{"kind":"split","id":2,"axis":"row","ratio":1,"children":[{"weight":1,"node":\#(pane(4))},{"weight":1,"node":\#(pane(5))}]}"#,
      #"{"kind":"group","id":2,"members":[4],"color":"red","node":\#(pane(4))}"#,
      #"{"kind":"split","id":2,"axis":"row","children":[{"weight":1,"min":3,"node":\#(pane(4))},{"weight":1,"node":\#(pane(5))}]}"#,
    ]

    for bad in cases {
      let tree =
        #"{"kind":"split","id":3,"axis":"column","children":[{"weight":1,"node":\#(pane(1))},{"weight":1,"node":\#(bad)}]}"#
      let data = file([window(tree)])

      XCTAssertEqual(try LayoutCodec.decode(data).windows[0].tree.paneIDs, [NodeID(rawValue: 1)])
      XCTAssertTrue(try written(data).contains(#""node":\#(bad)}"#), bad)
    }
  }

  /// Catches a member this build does not know at the top of the file being dropped on save.
  func testAnUnknownTopLevelMemberIsWrittenBackAsRead() throws {
    let extra = #"{ "a" : [1, 2.50] }"#
    let data = Data(
      #"{"version":\#(LayoutCodec.currentVersion),"windows":[\#(window(pane(1)))],"later":\#(extra)}"#
        .utf8)

    let text = try written(data)
    XCTAssertTrue(text.contains(#""later":\#(extra)"#), text)
  }

  /// Catches a window with no tree, or with a member this build does not know, that costs the file
  /// or loses the member. The window is kept whole, byte for byte, and the next window reads.
  func testAWindowWithNoTreeOrAnUnknownMemberIsKeptWhole() throws {
    let cases = [
      #"{\#(frame),"highWaterMark":3}"#,
      window(pane(1), extra: #""tabs":[1],"#),
      #"{"frame":{"x":0,"y":0,"width":900,"height":600,"z":1},"tree":\#(pane(1))}"#,
      #"{\#(frame),"screen":{"x":0,"y":0,"width":9,"height":9,"scale":2},"tree":\#(pane(1))}"#,
      "17",
    ]

    for kept in cases {
      let data = file([kept, window(pane(1, "next"))])

      let layout = try LayoutCodec.decode(data)

      XCTAssertEqual(layout.windows.count, 1, kept)
      XCTAssertEqual(layout.windows[0].tree.paneIDs, [NodeID(rawValue: 1)], kept)
      XCTAssertTrue(try written(data).contains(#""windows":[\#(kept),"#), kept)
    }
  }

  // MARK: Groups

  private func group(_ id: Int, members: [Int], node: String) -> String {
    let list = members.map(String.init).joined(separator: ",")
    return #"{"kind":"group","id":\#(id),"members":[\#(list)],"node":\#(node)}"#
  }

  private func row(_ id: Int, _ children: [String]) -> String {
    let entries = children.map { #"{"weight":1,"node":\#($0)}"# }.joined(separator: ",")
    return #"{"kind":"split","id":\#(id),"axis":"row","children":[\#(entries)]}"#
  }

  /// Catches a group that holds a stand-in being saved without a member it named, which may be a
  /// pane inside the kept bytes. The group is kept whole, and so is a group around it, since the
  /// outer list names a pane that is no longer readable. A sibling outside both still reads.
  func testAGroupAroundAStandInThatNamesAMissingMemberIsKeptThroughNestedGroups() throws {
    let future = #"{"kind":"future","id":4}"#
    let inner = group(5, members: [2, 4], node: row(6, [pane(2), future]))
    let outer = group(7, members: [2], node: inner)
    let data = file([window(row(8, [outer, pane(1)]))])

    let layout = try LayoutCodec.decode(data)

    guard case .split(_, _, let children) = layout.windows[0].tree, case .kept = children[0].node
    else { return XCTFail("the outer group should be kept whole") }

    XCTAssertEqual(layout.windows[0].tree.paneIDs, [NodeID(rawValue: 1)])
    XCTAssertTrue(try written(data).contains(#""node":\#(outer)}"#))
  }

  /// Catches a group with no stand-in that is kept whole over a damaged member list. It drops the
  /// member, as before.
  func testAGroupWithNoStandInDropsAMemberItCannotFind() throws {
    let data = file([window(group(5, members: [2, 9], node: row(6, [pane(2), pane(3)])))])

    guard case .group(_, _, let members, _, _) = try LayoutCodec.decode(data).windows[0].tree else {
      return XCTFail("expected a group")
    }

    XCTAssertEqual(members, [NodeID(rawValue: 2)])
  }

  /// Catches a stand-in's fresh ID, or an ID inside its bytes, counting as a member the list names.
  /// The group names only readable panes, so it reads even with a stand-in under it. The rule is
  /// checked against the file's IDs, and the stand-in has none in this build.
  func testAGroupNamingOnlyReadablePanesReadsAroundAStandIn() throws {
    let future = #"{"kind":"future","id":4}"#
    let data = file([window(group(5, members: [2], node: row(6, [pane(2), future])))])

    guard case .group(_, _, let members, _, let node) = try LayoutCodec.decode(data).windows[0].tree
    else { return XCTFail("the group should read") }

    XCTAssertEqual(members, [NodeID(rawValue: 2)])
    XCTAssertTrue(node.holdsKeptNode)
    XCTAssertEqual(node.paneIDs, [NodeID(rawValue: 2)])
  }

  // MARK: Repaired values

  /// Catches a bad weight, a missing frame, or a bad screen, focus, or mark that costs the window
  /// or the file. Each is repaired or left out, and the window reads.
  func testBadValuesAreRepairedOrLeftOut() throws {
    let tree =
      #"{"kind":"split","id":3,"axis":"row","children":[{"weight":"big","node":\#(pane(1))},{"weight":-2,"node":\#(pane(2))},{"node":\#(pane(4))}]}"#
    let text =
      #"{"screen":"main","focusedPane":"one","highWaterMark":[1],"tree":\#(tree)}"#
    let data = file([text, #"{"frame":7,"tree":\#(pane(1))}"#])

    let layout = try LayoutCodec.decode(data)

    XCTAssertEqual(layout.windows.count, 2)
    XCTAssertEqual(layout.windows[0].frame, LayoutCodec.defaultFrame)
    XCTAssertNil(layout.windows[0].screen)
    XCTAssertNil(layout.windows[0].focusedPane)
    XCTAssertEqual(layout.windows[0].highWaterMark, 4)
    XCTAssertEqual(layout.windows[1].frame, LayoutCodec.defaultFrame)

    guard case .split(_, _, let children) = layout.windows[0].tree else {
      return XCTFail("expected a split")
    }

    for child in children {
      XCTAssertEqual(child.weight, 1.0 / 3, accuracy: 1e-12)
    }
  }

  /// Catches a focus inside kept bytes that is dropped. The reader keeps the file's focus when it
  /// met that ID in a node it kept, so the window can put the focus on the stand-in.
  func testAFocusInsideKeptBytesIsKept() throws {
    let future = #"{"kind":"future","id":4}"#
    let data = file([window(row(3, [pane(1), future]), extra: #""focusedPane":4,"#)])

    XCTAssertEqual(try LayoutCodec.decode(data).windows[0].focusedPane, NodeID(rawValue: 4))
  }

  /// Catches a focus that is dropped when the focused pane is kept for a member this build does not
  /// know, or sits in a kept node inside a group that is then kept whole. The reader notes a node's
  /// ID before it checks the node, and an enclosing kept node carries the IDs met inside it.
  func testAFocusInsideAKeptPaneOrANestedKeptNodeIsKept() throws {
    let pinned =
      #"{"kind":"pane","id":4,"pinned":true,"applet":{"type":"fake","version":1,"payload":"x"}}"#
    let paneFile = file([window(row(3, [pane(1), pinned]), extra: #""focusedPane":4,"#)])

    XCTAssertEqual(try LayoutCodec.decode(paneFile).windows[0].focusedPane, NodeID(rawValue: 4))

    let future = #"{"kind":"future","id":4}"#
    let inner = group(5, members: [2, 4], node: row(6, [pane(2), future]))
    let outer = group(7, members: [2], node: inner)
    let groupFile = file([window(row(8, [outer, pane(1)]), extra: #""focusedPane":4,"#)])
    let layout = try LayoutCodec.decode(groupFile)

    XCTAssertEqual(layout.windows[0].focusedPane, NodeID(rawValue: 4))

    guard case .split(_, _, let children) = layout.windows[0].tree,
      case .kept(let kept) = children[0].node
    else { return XCTFail("the outer group should be kept whole") }

    XCTAssertTrue(kept.seenIDs.contains(NodeID(rawValue: 4)))
    XCTAssertEqual(kept.kind, "group")
  }

  /// Catches a focus that names a readable split or group, which is no pane. It is dropped, as
  /// before. Only a kept node's IDs may name a focus that is not a pane of the tree.
  func testAFocusNamingAReadableSplitIsDropped() throws {
    let data = file([window(row(3, [pane(1), pane(2)]), extra: #""focusedPane":3,"#)])

    XCTAssertNil(try LayoutCodec.decode(data).windows[0].focusedPane)
  }

  // MARK: Descriptions

  /// Catches a description with a member beside its type, version, and payload that restores as
  /// its applet and loses the member on save. It reads as unreadable and keeps its bytes.
  func testAMemberBesideADescriptionsWrapperMakesItAPlaceholder() throws {
    let applet = #"{"type":"fake","version":1,"payload":"x","origin":"elsewhere"}"#
    let node = #"{"kind":"pane","id":1,"applet":\#(applet)}"#
    let data = file([window(node)])

    guard case .pane(_, let description, _) = try LayoutCodec.decode(data).windows[0].tree else {
      return XCTFail("expected a pane")
    }

    XCTAssertEqual(description.type, "unreadable")
    XCTAssertEqual(description.verbatim, Data(applet.utf8))
    XCTAssertTrue(try written(data).contains(#""applet":\#(applet)}"#))
  }

  // MARK: Versions

  /// Catches a build that writes an older version, or stops reading the earlier ones.
  func testThisBuildWritesVersion6AndReadsVersions1To5() throws {
    XCTAssertEqual(LayoutCodec.currentVersion, 6)

    for version in 1...5 {
      let layout = try LayoutCodec.decode(file([window(pane(1))], version: version))

      XCTAssertEqual(layout.windows[0].tree.paneIDs, [NodeID(rawValue: 1)], "\(version)")
    }

    XCTAssertTrue(try written(file([window(pane(1))], version: 5)).hasPrefix(#"{"version":6,"#))
  }

  /// Catches a member added to an object the version rule pins with no version move. A build at
  /// this version that does not know the member would keep the whole object unread. Moving the
  /// version for such a member is the rule. Update this list, and the version, together.
  func testTheMembersOfEachPinnedObjectMoveTheVersion() {
    let pinned: [String: Set<String>] = [
      "file": ["version", "windows"],
      "window": ["frame", "screen", "focusedPane", "highWaterMark", "tree"],
      "rect": ["x", "y", "width", "height"],
      "pane": ["kind", "id", "control", "applet"],
      "split": ["kind", "id", "axis", "children"],
      "group": ["kind", "id", "source", "members", "controller", "node"],
      "child": ["weight", "node"],
      "description": ["type", "version", "payload"],
    ]

    XCTAssertEqual(
      LayoutCodec.knownMembers, pinned,
      "A member of a window, pane, split, group, child entry, frame, screen, or description "
        + "wrapper changed. The version moves for that, by the list on LayoutMigrations.standard.")
    XCTAssertEqual(
      LayoutCodec.currentVersion, 6,
      "The version moved. Update the pinned members above to this version's.")
  }

  /// Catches a writer that puts a member in a file that its own reader does not know, so this
  /// build's own files would read back as stand-ins. A layout using every member decodes with no
  /// kept node, and every object it writes holds only pinned members.
  func testTheWriterWritesOnlyMembersItsReaderKnows() throws {
    let exec = try ExecDeclaration(
      arguments: ["/bin/echo", "hi"], directory: "/tmp", environmentKeys: ["HOME"])
    let control = SavedPaneControl(access: .remoteControlled, driver: .exec, exec: exec)
    let record = SavedGroupRecord(artifact: "package", kind: "version", id: "x", value: "v")
    let paneNode = SavedNode.pane(
      id: NodeID(rawValue: 1), applet: fakeDescription("a"), control: control)
    let tree = SavedNode.split(
      id: NodeID(rawValue: 2), axis: .row,
      children: [
        SavedChild(
          node: .group(
            id: NodeID(rawValue: 3), source: NodeID(rawValue: 1), members: [NodeID(rawValue: 1)],
            record: record, node: paneNode), weight: 0.5),
        SavedChild(node: .pane(id: NodeID(rawValue: 4), applet: fakeDescription("b")), weight: 0.5),
      ])
    let layout = SavedLayout(windows: [
      SavedWindow(
        frame: CGRect(x: 1, y: 2, width: 300, height: 200),
        screen: CGRect(x: 0, y: 0, width: 1440, height: 900), tree: tree,
        focusedPane: NodeID(rawValue: 4), highWaterMark: 9)
    ])

    let data = try LayoutCodec.encode(layout)

    let decoded = try LayoutCodec.decode(data)

    XCTAssertEqual(decoded.windows.count, 1)
    XCTAssertFalse(decoded.windows[0].tree.holdsKeptNode)
    XCTAssertEqual(decoded.windows[0].tree.paneIDs, tree.paneIDs)
    XCTAssertEqual(try LayoutCodec.encode(decoded), data)

    func check(_ value: Any, as object: String) {
      guard let members = value as? [String: Any] else { return }

      let known = LayoutCodec.knownMembers[object] ?? []
      XCTAssertTrue(Set(members.keys).isSubset(of: known), "\(object): \(members.keys.sorted())")
    }

    // A control or record this build wrote must read back in full, or it would be kept unread.
    func entry(_ value: Any, as object: String) {
      guard let members = value as? [String: Any] else { return XCTFail("\(object) is no object") }

      let known = LayoutCodec.entryMembers[object] ?? []
      XCTAssertTrue(Set(members.keys).isSubset(of: known), "\(object): \(members.keys.sorted())")
    }

    guard case .split(_, _, let children) = decoded.windows[0].tree,
      case .group(_, _, _, let readRecord, .pane(_, _, let readControl)) = children[0].node
    else { return XCTFail("the tree did not read back as written") }

    XCTAssertTrue(readControl.isReadable)
    XCTAssertEqual(readControl.withoutBytes, control)
    XCTAssertEqual(readRecord?.isReadable, true)

    let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    check(root, as: "file")

    let window = try XCTUnwrap((root["windows"] as? [[String: Any]])?.first)
    check(window, as: "window")
    check(window["frame"] as Any, as: "rect")
    check(window["screen"] as Any, as: "rect")

    func walk(_ node: [String: Any]) {
      let kind = node["kind"] as? String ?? ""
      check(node, as: kind)

      if let description = node["applet"] { check(description, as: "description") }

      if let control = node["control"] as? [String: Any] {
        entry(control, as: "control")

        if let exec = control["exec"] { entry(exec, as: "exec") }
      }

      if let record = node["controller"] { entry(record, as: "record") }
      if let inner = node["node"] as? [String: Any] { walk(inner) }

      for child in node["children"] as? [[String: Any]] ?? [] {
        check(child, as: "child")
        if let inner = child["node"] as? [String: Any] { walk(inner) }
      }
    }

    walk(try XCTUnwrap(window["tree"] as? [String: Any]))
  }
}
