import AppletKit
import CoreGraphics
import Foundation
import PaneModel

/// Why a layout file could not be read as a whole.
///
/// An applet description that is unknown, newer, or corrupt is not one of these. It becomes a
/// placeholder pane. A window or a node the reader cannot read is not one either. It is kept as
/// bytes and opens as a stand-in.
public enum LayoutReadError: Error, Equatable, CustomStringConvertible {
  /// The bytes are not a JSON document with the expected top level.
  case unreadable(String)

  /// The file was written by a newer build.
  case newerSchema(found: Int, supported: Int)

  /// The file is older than any version this build can upgrade from.
  case olderSchema(found: Int)

  public var description: String {
    switch self {
    case .unreadable(let reason):
      return "the file is not a readable layout: \(reason)"

    case .newerSchema(let found, let supported):
      return "the file uses schema version \(found), and this build reads up to \(supported)"

    case .olderSchema(let found):
      return "the file uses schema version \(found), which this build cannot upgrade"
    }
  }
}

/// Upgrades a layout document one schema version at a time.
public struct LayoutMigrations: Sendable {
  public typealias Step = @Sendable (Data) throws -> Data

  /// Maps a version to the step that turns a document of that version into the next one.
  private let steps: [Int: Step]

  public init(steps: [Int: Step] = [:]) {
    self.steps = steps
  }

  /// The steps this build ships.
  ///
  /// The version moves only for a change a reader at the earlier version cannot keep unread:
  ///
  /// - a member added to a window, a pane, a split, a group, a split's child entry, a window's frame
  ///   or screen, or the wrapper around a description
  /// - an existing kind or value that changes meaning
  /// - a new valid range for any value the reader repairs or leaves out: a split weight, a window's
  ///   frame, its screen, its focused pane, its high-water mark, or a node ID
  /// - a change to the top-level `version` or `windows`
  /// - a new node kind that is not valid wherever a pane is
  ///
  /// Nothing else moves it. A new node kind becomes a stand-in pane in a build that does not know
  /// it, and a change inside a pane's control or a group's record is that entry's own. Each is kept
  /// unread and written back. `LayoutCodec.knownMembers` lists the members the version pins.
  ///
  /// Version 2 adds the group node and a pane's saved control. A version 1 file holds neither, so
  /// its windows read as they are, and every pane comes back disconnected with no group.
  ///
  /// Version 3 adds a pane's exec declaration to its saved control. A version 2 reader would drop
  /// it on its next save, so the version moves. A version 2 file holds none, so its windows read
  /// as they are.
  ///
  /// Version 4 lets a pane's exec declaration name a package folder. A version 3 reader would
  /// read the declaration without its package and could save it as a bare program, so the version
  /// moves. A version 3 file holds no package, so its windows read as they are.
  ///
  /// Version 5 lets a group name the controller it last belonged to. A version 4 reader would drop
  /// the record on its next save, so the version moves. A version 4 file holds none, so its groups
  /// read with no record.
  ///
  /// Version 6 keeps what it cannot read. A node, a window, or a top-level member it cannot read is
  /// kept as bytes and written back, where a reader at version 5 or below would drop a member it
  /// does not know and save the entry without it. A version 5 file holds nothing a version 6
  /// reader keeps unread that it did not write, so its windows read as they are.
  public static let standard = LayoutMigrations(steps: [
    1: LayoutCodec.upgradeFromVersion1, 2: LayoutCodec.upgradeFromVersion2,
    3: LayoutCodec.upgradeFromVersion3, 4: LayoutCodec.upgradeFromVersion4,
    5: LayoutCodec.upgradeFromVersion5,
  ])

  /// Upgrades `document` from `version` to `target`, applying each step in turn. A missing step
  /// means the version is not upgradable. The result carries the target version.
  func upgrade(_ document: Data, from version: Int, to target: Int) throws -> Data {
    var data = document
    var current = version

    while current < target {
      guard let step = steps[current] else { throw LayoutReadError.olderSchema(found: version) }

      data = try step(data)
      current += 1
    }

    return data
  }
}

/// Reads and writes the layout file's JSON.
///
/// The top level is `{"version": 6, "windows": [...]}`.
///
/// A window holds its frame, its screen, its focused pane, the high-water mark of its node IDs,
/// and a tree. A tree node is a pane with an applet description, a split with an axis and
/// weighted children, or a group around one node. A pane may name the control it had, and a
/// group names its source and its members. Neither grants anything on restore.
///
/// Each description keeps its own type and version.
public enum LayoutCodec {
  /// The largest node ID or high-water mark a file may hold. A larger value is never written by
  /// this build. A hand-edited one could make the allocator run out of IDs.
  public static let maximumNodeID: UInt64 = 1 << 48

  /// The schema version this build writes. `LayoutMigrations.standard` lists the changes that move
  /// it. Any other change leaves it where it is.
  public static let currentVersion = 6

  /// The members of each object the version rule pins, by object. A member outside its object's
  /// list makes the object unread. Adding one moves the version, per `LayoutMigrations.standard`.
  ///
  /// A pane's control and a group's controller record are absent: each is one entry of its own,
  /// and a change inside it moves nothing.
  public static let knownMembers: [String: Set<String>] = [
    "file": ["version", "windows"],
    "window": ["frame", "screen", "focusedPane", "highWaterMark", "tree"],
    "rect": ["x", "y", "width", "height"],
    "pane": ["kind", "id", "control", "applet"],
    "split": ["kind", "id", "axis", "children"],
    "group": ["kind", "id", "source", "members", "controller", "node"],
    "child": ["weight", "node"],
    "description": ["type", "version", "payload"],
  ]

  /// The members this build reads in a pane's control, its exec declaration, and a group's
  /// controller record.
  ///
  /// Each of these is one entry the version does not pin. One with a member outside its list is
  /// kept unread as a whole and written back. A newer member then never moves the version and is
  /// never dropped.
  static let entryMembers: [String: Set<String>] = [
    "control": ["access", "driver", "exec"],
    "exec": ["package", "argv", "directory", "environmentKeys"],
    "record": ["artifact", "kind", "id", "value"],
  ]

  /// The node kinds this build reads. Any other kind is kept as a stand-in pane.
  static let nodeKinds: Set<String> = ["pane", "split", "group"]

  /// The frame a window takes when its saved one is missing or not usable.
  public static let defaultFrame = CGRect(x: 0, y: 0, width: 960, height: 640)

  /// A version 1 document carries over unchanged under the version 2 number. Only the windows
  /// list is kept, byte for byte, so no applet description is rewritten.
  @Sendable
  static func upgradeFromVersion1(_ document: Data) throws -> Data {
    guard let windows = try RawJSON(document).member("windows") else {
      throw LayoutReadError.unreadable("the windows list is missing")
    }

    return Data(#"{"version":2,"windows":"#.utf8) + windows.bytes + Data("}".utf8)
  }

  /// A version 2 document carries over unchanged under the version 3 number, the same way.
  @Sendable
  static func upgradeFromVersion2(_ document: Data) throws -> Data {
    guard let windows = try RawJSON(document).member("windows") else {
      throw LayoutReadError.unreadable("the windows list is missing")
    }

    return Data(#"{"version":3,"windows":"#.utf8) + windows.bytes + Data("}".utf8)
  }

  /// A version 3 document carries over unchanged under the version 4 number, the same way.
  @Sendable
  static func upgradeFromVersion3(_ document: Data) throws -> Data {
    guard let windows = try RawJSON(document).member("windows") else {
      throw LayoutReadError.unreadable("the windows list is missing")
    }

    return Data(#"{"version":4,"windows":"#.utf8) + windows.bytes + Data("}".utf8)
  }

  /// A version 4 document carries over unchanged under the version 5 number, the same way.
  @Sendable
  static func upgradeFromVersion4(_ document: Data) throws -> Data {
    guard let windows = try RawJSON(document).member("windows") else {
      throw LayoutReadError.unreadable("the windows list is missing")
    }

    return Data(#"{"version":5,"windows":"#.utf8) + windows.bytes + Data("}".utf8)
  }

  /// A version 5 document carries over unchanged under the version 6 number, the same way.
  @Sendable
  static func upgradeFromVersion5(_ document: Data) throws -> Data {
    guard let windows = try RawJSON(document).member("windows") else {
      throw LayoutReadError.unreadable("the windows list is missing")
    }

    return Data(#"{"version":6,"windows":"#.utf8) + windows.bytes + Data("}".utf8)
  }

  // MARK: Writing

  /// Writes the layout. A weight that is not a positive finite number is replaced by an equal
  /// share, and a frame that is not usable by a default one, so one bad number can never make the
  /// next launch reject the whole file.
  ///
  /// A kept window, node, or top-level member is written as its exact bytes, in its own slot.
  public static func encode(_ layout: SavedLayout) throws -> Data {
    var members: [(String, JSONOut)] = [
      ("version", .integer(Int64(currentVersion))),
      ("windows", .array(try layout.entries.map(encode))),
    ]

    for kept in layout.keptMembers {
      members.append((kept.key, .raw(kept.bytes)))
    }

    return JSONOut.object(members).serialized()
  }

  private static func encode(_ entry: SavedLayoutEntry) throws -> JSONOut {
    switch entry {
    case .window(let window): return try encode(window)
    case .kept(let kept): return .raw(kept.bytes)
    }
  }

  private static func encode(_ window: SavedWindow) throws -> JSONOut {
    let usable =
      window.frame.minX.isFinite && window.frame.minY.isFinite && window.frame.width.isFinite
      && window.frame.height.isFinite && window.frame.width > 0 && window.frame.height > 0
    let frame = usable ? window.frame : defaultFrame

    var members: [(String, JSONOut)] = [("frame", encode(frame))]

    if let screen = window.screen, screen.width.isFinite, screen.height.isFinite,
      screen.minX.isFinite, screen.minY.isFinite, screen.width > 0, screen.height > 0
    {
      members.append(("screen", encode(screen)))
    }

    if let focused = window.focusedPane {
      members.append(("focusedPane", .unsigned(focused.rawValue)))
    }

    members.append(("highWaterMark", .unsigned(window.highWaterMark)))
    members.append(("tree", try encode(window.tree)))
    return .object(members)
  }

  private static func encode(_ record: SavedGroupRecord) -> JSONOut {
    if let verbatim = record.verbatim { return .raw(verbatim) }

    var fields: [(String, JSONOut)] = [
      ("artifact", .string(record.artifact)), ("kind", .string(record.kind)),
    ]

    if let id = record.id { fields.append(("id", .string(id))) }

    fields.append(("value", .string(record.value)))

    return .object(fields)
  }

  private static func encode(_ rect: CGRect) -> JSONOut {
    .object([
      ("x", .number(rect.minX)), ("y", .number(rect.minY)),
      ("width", .number(rect.width)), ("height", .number(rect.height)),
    ])
  }

  private static func encode(_ node: SavedNode) throws -> JSONOut {
    switch node {
    case .kept(let kept):
      return .raw(kept.bytes)

    case .pane(let id, let applet, let control):
      var members: [(String, JSONOut)] = [
        ("kind", .string("pane")), ("id", .unsigned(id.rawValue)),
      ]

      if let verbatim = control.verbatim {
        members.append(("control", .raw(verbatim)))
      } else if control != .disconnected {
        var fields: [(String, JSONOut)] = [
          ("access", .string(control.access.rawValue)),
          ("driver", .string(control.driver.rawValue)),
        ]

        if let exec = control.exec {
          var declaration: [(String, JSONOut)] = []

          if let package = exec.package { declaration.append(("package", .string(package))) }

          declaration.append(("argv", .array(exec.arguments.map(JSONOut.string))))

          if let directory = exec.directory {
            declaration.append(("directory", .string(directory)))
          }

          declaration.append(("environmentKeys", .array(exec.environmentKeys.map(JSONOut.string))))
          fields.append(("exec", .object(declaration)))
        }

        members.append(("control", .object(fields)))
      }

      members.append(("applet", try encode(applet)))
      return .object(members)

    case .group(let id, let source, let groupMembers, let record, let inner):
      var members: [(String, JSONOut)] = [
        ("kind", .string("group")), ("id", .unsigned(id.rawValue)),
      ]

      if let source { members.append(("source", .unsigned(source.rawValue))) }

      members.append(("members", .array(groupMembers.sorted().map { .unsigned($0.rawValue) })))

      if let record { members.append(("controller", encode(record))) }

      members.append(("node", try encode(inner)))
      return .object(members)

    case .split(let id, let axis, let children):
      return .object([
        ("kind", .string("split")), ("id", .unsigned(id.rawValue)),
        ("axis", .string(axis == .row ? "row" : "column")),
        (
          "children",
          .array(
            try children.map {
              let valid = $0.weight.isFinite && $0.weight > 0
              let weight = valid ? $0.weight : 1 / Double(children.count)
              return .object([("weight", .number(weight)), ("node", try encode($0.node))])
            })
        ),
      ])
    }
  }

  private static func encode(_ description: AppletDescription) throws -> JSONOut {
    if let verbatim = description.verbatim {
      return .raw(verbatim)
    }

    return .object([
      ("type", .string(description.type)), ("version", .integer(Int64(description.version))),
      ("payload", .raw(try JSONEncoder().encode(description.payload))),
    ])
  }

  // MARK: Reading

  /// Reads a layout file. Throws only when the file as a whole cannot be used: it is not JSON, it
  /// has no version or windows list, or its version is newer or cannot be upgraded.
  ///
  /// A window, a node, or a top-level member that cannot be read is kept as its bytes. An applet
  /// description that cannot be read comes back as a description with its bytes in `verbatim`, and
  /// the applet type ID `unreadable` when it has no type.
  public static func decode(
    _ data: Data, migrations: LayoutMigrations = .standard
  ) throws -> SavedLayout {
    MainThreadDecodeProbe.record()

    do {
      _ = try JSONSerialization.jsonObject(with: data, options: [])
    } catch {
      throw LayoutReadError.unreadable("\(error.localizedDescription)")
    }

    let root = RawJSON(data)

    guard let versionValue = try? root.member("version"), let version = versionValue.integer else {
      throw LayoutReadError.unreadable("the version is missing or not an integer")
    }

    guard version <= currentVersion else {
      throw LayoutReadError.newerSchema(found: version, supported: currentVersion)
    }

    guard version >= 1 else { throw LayoutReadError.olderSchema(found: version) }

    let upgraded = try migrations.upgrade(data, from: version, to: currentVersion)
    return try decodeCurrent(RawJSON(upgraded))
  }

  private static func decodeCurrent(_ root: RawJSON) throws -> SavedLayout {
    do {
      let top = try root.members()

      guard let windowList = top.last(where: { $0.key == "windows" })?.value else {
        throw LayoutReadError.unreadable("the windows list is missing")
      }

      let topKeys = knownMembers["file"] ?? []
      var kept: [KeptMember] = []
      var keptKeys = Set<String>()

      // A repeated unknown key is kept once, as its last value, as JSON reads a repeated key.
      for member in top.reversed() where !topKeys.contains(member.key) {
        if keptKeys.insert(member.key).inserted {
          kept.insert(KeptMember(key: member.key, bytes: member.value.bytes), at: 0)
        }
      }

      return SavedLayout(
        entries: try windowList.elements().map(decodeWindow), keptMembers: kept)
    } catch let error as LayoutReadError {
      throw error
    } catch {
      throw LayoutReadError.unreadable("\(error)")
    }
  }

  /// Why one window or node is kept as bytes. It never leaves the reader.
  private struct KeepUnread: Error {}

  /// A window. One with no tree, or with a member this build does not know on it, its frame, or its
  /// screen, is kept whole. A frame or screen that is not usable, and a focus or mark of the wrong
  /// type, are repaired or left out instead.
  private static func decodeWindow(_ raw: RawJSON) -> SavedLayoutEntry {
    guard let window = try? readWindow(raw) else { return .kept(KeptNode(bytes: raw.bytes)) }

    return .window(window)
  }

  private static func readWindow(_ raw: RawJSON) throws -> SavedWindow {
    let members = try Members(raw.members(), known: "window")

    var frame = defaultFrame
    if let value = members["frame"], let rect = try decodeRect(value) {
      frame = rect
    }

    var screen: CGRect?
    if let value = members["screen"] {
      screen = try decodeRect(value)
    }

    guard let treeValue = members["tree"] else { throw KeepUnread() }

    var seen = Set<NodeID>()
    var met = Set<NodeID>()
    let tree = decodeNode(treeValue, seen: &seen, met: &met)

    var focused: NodeID?
    if let value = members["focusedPane"]?.unsignedInteger {
      let candidate = NodeID(rawValue: value)
      let named = tree.paneIDs.contains(candidate) || tree.keptIDs.contains(candidate)
      focused = named ? candidate : nil
    }

    let stored = members["highWaterMark"]?.unsignedInteger ?? 0
    let mark = min(stored, maximumNodeID)

    return SavedWindow(
      frame: frame, screen: screen, tree: tree, focusedPane: focused, highWaterMark: mark)
  }

  /// A frame or a screen. One that is not an object, or not a usable rectangle, reads as nil. A
  /// member this build does not know throws, so its window is kept whole.
  private static func decodeRect(_ raw: RawJSON) throws -> CGRect? {
    guard let all = try? raw.members() else { return nil }

    let members = try Members(all, known: "rect")

    guard let x = members["x"]?.number, let y = members["y"]?.number,
      let width = members["width"]?.number, let height = members["height"]?.number,
      width > 0, height > 0
    else { return nil }

    return CGRect(x: x, y: y, width: width, height: height)
  }

  /// A node, or a kept node in its place. A node this build cannot read costs only itself.
  ///
  /// `seen` holds the IDs the readable tree takes. The IDs a kept node held never enter it, so a
  /// stand-in is opaque to the rest of the tree. `met` holds every valid ID the reader met, kept
  /// nodes included, and is never rolled back. A kept node records the ones met inside it, so the
  /// window's focus can find its stand-in.
  private static func decodeNode(
    _ raw: RawJSON, seen: inout Set<NodeID>, met: inout Set<NodeID>
  ) -> SavedNode {
    var trial = seen
    let before = met

    do {
      let node = try readNode(raw, seen: &trial, met: &met)
      seen = trial
      return node
    } catch {
      return .kept(
        KeptNode(
          bytes: raw.bytes, seenIDs: met.subtracting(before).sorted(),
          kind: (try? raw.member("kind"))?.text))
    }
  }

  private static func readNode(
    _ raw: RawJSON, seen: inout Set<NodeID>, met: inout Set<NodeID>
  ) throws -> SavedNode {
    let all = try raw.members()
    let id = try noteID(in: all, seen: &seen, met: &met)

    guard let kind = all.last(where: { $0.key == "kind" })?.value.text, nodeKinds.contains(kind)
    else { throw KeepUnread() }

    let members = try Members(all, known: kind)

    switch kind {
    case "pane":
      guard let applet = members["applet"] else { throw KeepUnread() }

      return .pane(
        id: id, applet: decodeDescription(applet), control: decodeControl(members["control"]))

    case "group":
      return try readGroup(id: id, members: members, seen: &seen, met: &met)

    default:
      return try readSplit(id: id, members: members, seen: &seen, met: &met)
    }
  }

  /// The node's ID, entered in `seen` and `met`. It is noted before any other check, so a node kept
  /// for its kind or a member still lets the focus find its stand-in. It throws when the ID is
  /// missing, out of range, or repeated.
  private static func noteID(
    in members: [(key: String, value: RawJSON)], seen: inout Set<NodeID>, met: inout Set<NodeID>
  ) throws -> NodeID {
    guard let value = members.last(where: { $0.key == "id" })?.value.unsignedInteger, value > 0,
      value <= maximumNodeID
    else { throw KeepUnread() }

    let id = NodeID(rawValue: value)
    met.insert(id)

    guard seen.insert(id).inserted else { throw KeepUnread() }

    return id
  }

  /// A group. One that holds a kept node, and whose member list names an ID that is not a readable
  /// pane under it, is kept whole, since the name may be a pane inside the kept bytes. Read without
  /// it, the group would be saved smaller. A group with no kept node drops such a member, so a
  /// damaged list can only shrink it.
  private static func readGroup(
    id: NodeID, members: Members, seen: inout Set<NodeID>, met: inout Set<NodeID>
  ) throws -> SavedNode {
    guard let nodeValue = members["node"] else { throw KeepUnread() }

    let inner = decodeNode(nodeValue, seen: &seen, met: &met)
    let panes = Set(inner.paneIDs)

    var source: NodeID?
    if let value = members["source"] {
      guard let raw = value.unsignedInteger, raw > 0, raw <= maximumNodeID else {
        throw KeepUnread()
      }

      source = NodeID(rawValue: raw)
    }

    guard let list = try? members["members"]?.elements() else { throw KeepUnread() }

    var listed: [NodeID] = []

    for item in list {
      guard let raw = item.unsignedInteger, raw > 0, raw <= maximumNodeID else {
        throw KeepUnread()
      }

      let member = NodeID(rawValue: raw)

      guard panes.contains(member) else {
        if inner.holdsKeptNode { throw KeepUnread() }

        continue
      }

      if !listed.contains(member) { listed.append(member) }
    }

    return .group(
      id: id, source: source, members: listed, record: decodeRecord(members["controller"]),
      node: inner)
  }

  /// A split. A weight that is not a positive number reads as an equal share. A child entry that is
  /// not an object, has no node, or holds a member this build does not know keeps the split.
  private static func readSplit(
    id: NodeID, members: Members, seen: inout Set<NodeID>, met: inout Set<NodeID>
  ) throws -> SavedNode {
    guard let axisName = members["axis"]?.text, axisName == "row" || axisName == "column"
    else { throw KeepUnread() }

    guard let list = try? members["children"]?.elements(), list.count >= 2 else {
      throw KeepUnread()
    }

    var children: [SavedChild] = []

    for item in list {
      let entry = try Members(item.members(), known: "child")

      guard let nodeValue = entry["node"] else { throw KeepUnread() }

      let share = 1 / Double(list.count)
      let weight = entry["weight"]?.number.flatMap { $0 > 0 ? $0 : nil } ?? share

      children.append(
        SavedChild(node: decodeNode(nodeValue, seen: &seen, met: &met), weight: weight))
    }

    return .split(id: id, axis: axisName == "row" ? .row : .column, children: children)
  }

  /// A group's record, or nil when the group has none. A record of any other shape than its four
  /// strings is kept unread, so a damaged or newer record never makes the layout unreadable, never
  /// offers the group to anyone, and is written back as it was.
  private static func decodeRecord(_ raw: RawJSON?) -> SavedGroupRecord? {
    guard let raw else { return nil }

    guard let members = try? Members(raw.members(), known: "record", in: entryMembers),
      let artifact = members["artifact"]?.text, let kind = members["kind"]?.text,
      let value = members["value"]?.text
    else { return .unread(raw.bytes) }

    var id: String?

    if let idValue = members["id"] {
      guard let text = idValue.text else { return .unread(raw.bytes) }

      id = text
    }

    return .read(artifact: artifact, kind: kind, id: id, value: value, bytes: raw.bytes)
  }

  /// A pane's saved control, or disconnected when the pane has none.
  ///
  /// One this build cannot read in full is kept unread: an access mode or a driver it does not
  /// know, a member it does not know, an exec driver with no declaration it can read, or a
  /// declaration it cannot read.
  ///
  /// An unread control is only intent. It grants nothing and declares nothing.
  private static func decodeControl(_ raw: RawJSON?) -> SavedPaneControl {
    guard let raw else { return .disconnected }

    guard let members = try? Members(raw.members(), known: "control", in: entryMembers),
      let access = members["access"]?.text.flatMap(PaneAccessMode.init(rawValue:))
    else { return .unread(raw.bytes) }

    var driver = PaneDriverKind.none

    if let value = members["driver"] {
      guard let known = value.text.flatMap(PaneDriverKind.init(rawValue:)) else {
        return .unread(raw.bytes)
      }

      driver = known
    }

    var exec: ExecDeclaration?

    if let value = members["exec"] {
      guard let declaration = decodeExec(value) else { return .unread(raw.bytes) }

      exec = declaration
    }

    if driver == .exec, exec == nil { return .unread(raw.bytes) }

    return .read(access: access, driver: driver, exec: exec, bytes: raw.bytes)
  }

  /// A saved exec declaration, or nil when it cannot be read.
  ///
  /// One that is damaged, holds a member this build does not know, or that the declaration's own
  /// checks refuse reads as none, so a damaged file can never name a program to run. Its control
  /// is then kept unread.
  ///
  /// An interpreter path is such an unknown member, so a hand edit can never run a trusted package
  /// under a binary of its own choosing.
  private static func decodeExec(_ raw: RawJSON) -> ExecDeclaration? {
    guard let members = try? Members(raw.members(), known: "exec", in: entryMembers),
      let argv = try? members["argv"]?.elements().map({ $0.text }),
      let keys = try? (members["environmentKeys"]?.elements() ?? []).map({ $0.text })
    else { return nil }

    let arguments = argv.compactMap { $0 }
    let names = keys.compactMap { $0 }

    guard arguments.count == argv.count, names.count == keys.count else { return nil }

    var directory: String?

    if let value = members["directory"] {
      guard let text = value.text else { return nil }

      directory = text
    }

    // A package that is present and not text damages the whole declaration. It never reads as a
    // bare program, which would run the first argument as an executable.
    if let value = members["package"] {
      guard let package = value.text else { return nil }

      return try? ExecDeclaration(
        package: package, arguments: arguments, directory: directory, environmentKeys: names)
    }

    return try? ExecDeclaration(arguments: arguments, directory: directory, environmentKeys: names)
  }

  /// The members of one object, scanned once. The last of a repeated key wins, as in JSON.
  private struct Members {
    private let values: [String: RawJSON]

    init(_ members: [(key: String, value: RawJSON)]) {
      values = Dictionary(members.map { ($0.key, $0.value) }, uniquingKeysWith: { $1 })
    }

    /// The members of an object the version rule pins. A member outside its list throws, so the
    /// object is kept unread instead of saved without it.
    init(
      _ members: [(key: String, value: RawJSON)], known object: String,
      in table: [String: Set<String>] = LayoutCodec.knownMembers
    ) throws {
      let known = table[object] ?? []

      guard members.allSatisfy({ known.contains($0.key) }) else { throw KeepUnread() }

      self.init(members)
    }

    subscript(key: String) -> RawJSON? { values[key] }
  }

  /// Reads a description, and keeps its bytes whether or not it parses. The bytes are what a save
  /// writes back for an applet that could not be restored.
  ///
  /// A member beside the type, the version, and the payload makes the description unreadable, so
  /// its pane is a placeholder. A restored applet would save it without that member.
  static func decodeDescription(_ raw: RawJSON) -> AppletDescription {
    let known = knownMembers["description"] ?? []

    guard let members = try? raw.members(), members.allSatisfy({ known.contains($0.key) }),
      let type = members.last(where: { $0.key == "type" })?.value.text,
      let version = members.last(where: { $0.key == "version" })?.value.integer,
      let payloadBytes = members.last(where: { $0.key == "payload" })?.value.bytes,
      let payload = try? JSONDecoder().decode(JSONValue.self, from: payloadBytes)
    else {
      return AppletDescription(
        type: "unreadable", version: 0, payload: .null, verbatim: raw.bytes)
    }

    return AppletDescription(type: type, version: version, payload: payload, verbatim: raw.bytes)
  }
}
