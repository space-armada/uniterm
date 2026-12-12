import AppletKit
import CoreGraphics
import Foundation
import PaneModel

/// The control a pane had when the layout was saved. It is inert intent: a restored pane starts
/// disconnected with no driver whatever this says, and the user enables it again by hand.
///
/// An exec declaration this build makes saves its argv, its directory, and the names of the
/// environment keys it needs. It never holds an environment value, an approval, or a process, so a
/// restored exec pane runs nothing until the user chooses Run.
///
/// A control read from a file holds that file's bytes in `verbatim`, and a save writes them back
/// unchanged until the user or a program changes the control. A control this build cannot read in
/// full is unread: it reads as disconnected with no declaration, and only its bytes are kept. They
/// are written back as the file had them, whatever they hold, and nothing in them is acted on.
public struct SavedPaneControl: Sendable, Equatable {
  public var access: PaneAccessMode
  public var driver: PaneDriverKind
  public var exec: ExecDeclaration?

  /// The control's exact bytes from the file it was read from, or nil for a control made here.
  public private(set) var verbatim: Data?

  /// False for a control this build could not read in full. Its fields are then empty.
  public private(set) var isReadable = true

  public init(access: PaneAccessMode, driver: PaneDriverKind, exec: ExecDeclaration? = nil) {
    self.access = access
    self.driver = exec == nil ? driver : .exec
    self.exec = exec
  }

  public static let disconnected = SavedPaneControl(access: .disconnected, driver: .none)

  /// The control a file held, read in full, with the bytes it was read from.
  public static func read(
    access: PaneAccessMode, driver: PaneDriverKind, exec: ExecDeclaration?, bytes: Data
  ) -> SavedPaneControl {
    var control = SavedPaneControl(access: access, driver: driver, exec: exec)
    control.verbatim = bytes
    return control
  }

  /// A control this build cannot read. It grants nothing, declares nothing, and keeps its bytes.
  public static func unread(_ bytes: Data) -> SavedPaneControl {
    var control = SavedPaneControl.disconnected
    control.verbatim = bytes
    control.isReadable = false
    return control
  }

  /// The control without the bytes it was read from, as a change in this build leaves it. An
  /// unread control has nothing else, so it becomes disconnected.
  public var withoutBytes: SavedPaneControl {
    SavedPaneControl(access: access, driver: driver, exec: exec)
  }
}

/// The controller a saved group last belonged to, as the strings the layout file holds. It is a
/// hint for matching and display. It grants nothing. A group saved without one is never offered to
/// a controller that asks to reclaim it.
///
/// The fields mirror a remembered approval's selector. `artifact` is `package`, `file`, or `driver`.
/// `kind` is `version` or `identity`. `id` is the controller ID, and a file version has none.
/// `value` is the version digest or the key fingerprint.
///
/// A record read from a file holds that file's bytes in `verbatim`, and a save writes them back
/// unchanged until the group is given to another controller. A record this build cannot read as
/// these four strings is unread: its fields are empty, so no selector accepts it, and only its bytes
/// are kept.
public struct SavedGroupRecord: Sendable, Equatable {
  public var artifact: String
  public var kind: String
  public var id: String?
  public var value: String

  /// The record's exact bytes from the file it was read from, or nil for a record made here.
  public private(set) var verbatim: Data?

  /// False for a record this build could not read as its four strings.
  public private(set) var isReadable = true

  public init(artifact: String, kind: String, id: String?, value: String) {
    self.artifact = artifact
    self.kind = kind
    self.id = id
    self.value = value
  }

  /// The record a file held, read as its strings, with the bytes it was read from.
  public static func read(
    artifact: String, kind: String, id: String?, value: String, bytes: Data
  ) -> SavedGroupRecord {
    var record = SavedGroupRecord(artifact: artifact, kind: kind, id: id, value: value)
    record.verbatim = bytes
    return record
  }

  /// A record this build cannot read. It names no controller and keeps its bytes.
  public static func unread(_ bytes: Data) -> SavedGroupRecord {
    var record = SavedGroupRecord(artifact: "", kind: "", id: nil, value: "")
    record.verbatim = bytes
    record.isReadable = false
    return record
  }
}

/// A node or a window that this build cannot read, held as the exact bytes the file had. A save
/// writes the bytes back in the same slot, unchanged, so a build that reads them finds what it
/// wrote.
///
/// Nothing in the bytes is acted on. `seenIDs` are the node IDs the reader met in them before it
/// stopped. They place the window's focus on the stand-in and nothing else. They never name a node
/// of this build's tree.
public struct KeptNode: Sendable, Equatable {
  public let bytes: Data
  public let seenIDs: [NodeID]

  /// The kind the bytes name, when the reader found one as text. A stand-in shows it, and nothing
  /// acts on it. The reader reads it once, so the main thread never scans kept bytes.
  public let kind: String?

  public init(bytes: Data, seenIDs: [NodeID] = [], kind: String? = nil) {
    self.bytes = bytes
    self.seenIDs = seenIDs
    self.kind = kind
  }
}

/// A pane, a split, or a group, as the layout file holds it.
///
/// A group keeps its structure, its source, and its members as placement metadata. It has no
/// owner, since an owner is a live connection that a file cannot hold. Its record names the
/// controller that held it last, as a hint.
///
/// A kept node is one the reader could not read. It has no ID in this build. A window gives its
/// stand-in pane a fresh ID when it opens.
public indirect enum SavedNode: Sendable, Equatable {
  case pane(id: NodeID, applet: AppletDescription, control: SavedPaneControl)
  case kept(KeptNode)
  case split(id: NodeID, axis: Axis, children: [SavedChild])
  case group(
    id: NodeID, source: NodeID?, members: [NodeID], record: SavedGroupRecord?, node: SavedNode)

  /// A group saved with no record.
  public static func group(
    id: NodeID, source: NodeID?, members: [NodeID], node: SavedNode
  ) -> SavedNode {
    .group(id: id, source: source, members: members, record: nil, node: node)
  }

  /// A pane saved with no control intent.
  public static func pane(id: NodeID, applet: AppletDescription) -> SavedNode {
    .pane(id: id, applet: applet, control: .disconnected)
  }

  /// The IDs of every node under this one, in file order.
  public var allIDs: [NodeID] {
    switch self {
    case .pane(let id, _, _):
      return [id]

    case .split(let id, _, let children):
      return [id] + children.flatMap { $0.node.allIDs }

    case .group(let id, _, _, _, let node):
      return [id] + node.allIDs

    case .kept:
      return []
    }
  }

  /// The IDs of the panes under this node, in reading order.
  public var paneIDs: [NodeID] {
    switch self {
    case .pane(let id, _, _): return [id]
    case .split(_, _, let children): return children.flatMap { $0.node.paneIDs }
    case .group(_, _, _, _, let node): return node.paneIDs
    case .kept: return []
    }
  }

  /// Whether a kept node sits under this one, this node included.
  public var holdsKeptNode: Bool {
    switch self {
    case .pane: return false
    case .kept: return true
    case .split(_, _, let children): return children.contains { $0.node.holdsKeptNode }
    case .group(_, _, _, _, let node): return node.holdsKeptNode
    }
  }

  /// The IDs the reader met inside the kept nodes under this one.
  var keptIDs: [NodeID] {
    switch self {
    case .pane: return []
    case .kept(let kept): return kept.seenIDs
    case .split(_, _, let children): return children.flatMap { $0.node.keptIDs }
    case .group(_, _, _, _, let node): return node.keptIDs
    }
  }

  /// The IDs the reader met under this node, readable or inside kept bytes.
  var seenIDs: [NodeID] {
    switch self {
    case .pane(let id, _, _): return [id]
    case .kept(let kept): return kept.seenIDs
    case .split(let id, _, let children): return [id] + children.flatMap { $0.node.seenIDs }
    case .group(let id, _, _, _, let node): return [id] + node.seenIDs
    }
  }
}

public struct SavedChild: Sendable, Equatable {
  public var node: SavedNode
  public var weight: Double

  public init(node: SavedNode, weight: Double) {
    self.node = node
    self.weight = weight
  }
}

/// One window of the saved layout.
public struct SavedWindow: Sendable, Equatable {
  /// The window's frame in screen coordinates.
  public var frame: CGRect

  /// The frame of the screen the window was on, when it was on one.
  public var screen: CGRect?

  public var tree: SavedNode

  /// The pane that had focus, as the file names it. It is a pane of the tree, or an ID the reader
  /// met inside a kept node, which puts the focus on that node's stand-in.
  public var focusedPane: NodeID?

  /// The largest node ID the window's tree ever handed out. A restored tree starts its allocator
  /// from it, so an ID that was retired before the quit is never issued again. A closed pane is not
  /// in the file, and its ID stays below the mark. Each window has its own tree and so its own mark.
  ///
  /// The mark is at least every ID the reader met, inside kept nodes too, so a stand-in's fresh ID
  /// is never one its own bytes name.
  public var highWaterMark: UInt64

  public init(
    frame: CGRect, screen: CGRect?, tree: SavedNode, focusedPane: NodeID?, highWaterMark: UInt64
  ) {
    self.frame = frame
    self.screen = screen
    self.tree = tree
    self.focusedPane = focusedPane
    self.highWaterMark = max(highWaterMark, tree.seenIDs.map(\.rawValue).max() ?? 0)
  }
}

/// One entry of the file's windows list: a window this build reads, or one it keeps as bytes.
public enum SavedLayoutEntry: Sendable, Equatable {
  case window(SavedWindow)
  case kept(KeptNode)
}

/// A member of the file's top level that this build does not know, as its exact bytes.
public struct KeptMember: Sendable, Equatable {
  public let key: String
  public let bytes: Data

  public init(key: String, bytes: Data) {
    self.key = key
    self.bytes = bytes
  }
}

/// Everything the layout file holds: the windows, in file order, and any top-level member this
/// build does not know.
public struct SavedLayout: Sendable, Equatable {
  public var entries: [SavedLayoutEntry]
  public var keptMembers: [KeptMember]

  public init(entries: [SavedLayoutEntry], keptMembers: [KeptMember] = []) {
    self.entries = entries
    self.keptMembers = keptMembers
  }

  public init(windows: [SavedWindow]) {
    self.init(entries: windows.map { .window($0) })
  }

  /// The windows this build reads, in file order.
  public var windows: [SavedWindow] {
    entries.compactMap {
      guard case .window(let window) = $0 else { return nil }

      return window
    }
  }
}
