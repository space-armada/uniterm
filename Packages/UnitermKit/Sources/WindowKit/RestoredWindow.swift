import AppKit
import AppletKit
import LayoutKit
import PaneModel

/// One window of a saved layout, ready to become a window controller.
///
/// A window controller built from it restores each pane's applet from its saved description. A
/// description that cannot be restored becomes a placeholder pane that keeps the saved bytes.
public struct RestoredWindow: Sendable {
  let saved: SavedWindow

  /// The applets the launch prepared off the main thread, by pane. A pane with no entry is
  /// prepared on the main thread when the window builds it.
  let prepared: [NodeID: PreparedApplet]

  init(saved: SavedWindow, prepared: [NodeID: PreparedApplet] = [:]) {
    self.saved = saved
    self.prepared = prepared
  }

  /// Prepares every pane of a saved window. It runs each type's off-main step, so the launch calls
  /// it off the main thread. It moves and starts nothing.
  static func preparing(_ saved: SavedWindow, restorers: AppletRestorers) -> RestoredWindow {
    var prepared: [NodeID: PreparedApplet] = [:]

    collect(saved.tree, restorers: restorers, into: &prepared)

    return RestoredWindow(saved: saved, prepared: prepared)
  }

  private static func collect(
    _ node: SavedNode, restorers: AppletRestorers, into prepared: inout [NodeID: PreparedApplet]
  ) {
    switch node {
    case .pane(let id, let description, _):
      prepared[id] = restorers.prepare(description)

    case .split(_, _, let children):
      for child in children {
        collect(child.node, restorers: restorers, into: &prepared)
      }

    case .group(_, _, _, _, let inner):
      collect(inner, restorers: restorers, into: &prepared)

    case .kept:
      break
    }
  }
}

/// The panes of a restored window: the tree, one applet per pane, and the focus.
struct RestoredPanes {
  let tree: PaneTree
  let applets: [NodeID: any Applet]
  let focus: NodeID

  /// How many panes show a placeholder or a stand-in because their description or their node
  /// could not be restored.
  let placeholders: Int

  /// The focus the file named inside each stand-in's bytes, by stand-in pane.
  let keptFocus: [NodeID: NodeID]

  /// The control each pane had when the layout was saved. It is inert: every restored pane starts
  /// disconnected, and no group has an owner.
  let intents: [NodeID: SavedPaneControl]

  /// The saved record of each group that had one. A record is a hint, and it may be unreadable.
  let records: [NodeID: SavedGroupRecord]
}

@MainActor
enum PaneRestoration {
  /// Builds the tree and the applets. A description that the restorer refuses becomes a
  /// placeholder, and a kept node a stand-in with a fresh ID. Nothing is started.
  ///
  /// It cannot fail. The reader is the one check of whether this build can use a window, and a
  /// window it accepts always opens.
  ///
  /// The window starts these applets with the restore origin. A pane reopened by undo goes through
  /// `applet(for:prepared:restorers:)` alone and starts with the user origin.
  static func restore(
    _ window: RestoredWindow, restorers: AppletRestorers, metrics: PaneMetrics = .standard
  ) -> RestoredPanes {
    var state = State(window: window, restorers: restorers)

    let root = state.node(from: window.saved.tree)

    let tree = PaneTree(
      restoring: root, highWaterMark: state.allocator.highWaterMark, metrics: metrics)

    var focus = tree.paneIDs[0]
    var keptFocus: [NodeID: NodeID] = [:]

    if let saved = window.saved.focusedPane {
      if tree.paneIDs.contains(saved), state.applets[saved] as? StandInApplet == nil {
        focus = saved
      } else if let standIn = state.standIns.first(where: { $0.kept.seenIDs.contains(saved) }) {
        focus = standIn.pane
        keptFocus[standIn.pane] = saved
      }
    }

    return RestoredPanes(
      tree: tree, applets: state.applets, focus: focus, placeholders: state.placeholders,
      keptFocus: keptFocus, intents: state.intents, records: state.records)
  }

  /// What one restore builds as it walks the saved tree.
  @MainActor
  private struct State {
    let window: RestoredWindow
    let restorers: AppletRestorers

    /// Hands out each stand-in's fresh ID. It starts above every ID of the saved tree and the
    /// window's mark, so a stand-in never takes an ID the file names or one retired before.
    var allocator: NodeIDAllocator

    var applets: [NodeID: any Applet] = [:]
    var placeholders = 0
    var intents: [NodeID: SavedPaneControl] = [:]
    var records: [NodeID: SavedGroupRecord] = [:]
    var standIns: [(pane: NodeID, kept: KeptNode)] = []
    var seen = Set<NodeID>()

    init(window: RestoredWindow, restorers: AppletRestorers) {
      self.window = window
      self.restorers = restorers
      let highest = window.saved.tree.allIDs.map(\.rawValue).max() ?? 0
      allocator = NodeIDAllocator(highWaterMark: max(window.saved.highWaterMark, highest))
    }

    /// The ID a node takes. The reader never gives a zero or repeated ID. A tree built another
    /// way that has one still restores, with a fresh ID in its place, so each applet stays keyed
    /// by the ID its pane has in the tree.
    private mutating func unique(_ id: NodeID) -> NodeID {
      guard id.rawValue > 0, seen.insert(id).inserted else {
        let fresh = allocator.next()
        seen.insert(fresh)
        return fresh
      }

      return id
    }

    mutating func node(from saved: SavedNode) -> Node {
      switch saved {
      case .pane(let file, let description, let control):
        let id = unique(file)
        let restored = PaneRestoration.applet(
          for: description, prepared: window.prepared[file], restorers: restorers)
        applets[id] = restored.applet

        if restored.isPlaceholder {
          placeholders += 1
        }

        if control != .disconnected { intents[id] = control }

        return .pane(Pane(id: id))

      case .kept(let kept):
        let id = allocator.next()
        seen.insert(id)

        applets[id] = StandInApplet(keeping: kept.bytes, kind: kept.kind)
        placeholders += 1
        standIns.append((id, kept))

        return .pane(Pane(id: id))

      case .split(let file, let axis, let children):
        let id = unique(file)
        var nodes: [Child] = []

        for child in children {
          nodes.append(Child(node: node(from: child.node), weight: child.weight))
        }

        return .split(Split(id: id, axis: axis, children: nodes))

      // A restored group has no owner. A live connection must be granted it again by the user.
      case .group(let file, let source, let members, let record, let inner):
        let id = unique(file)
        let content = node(from: inner)

        if let record { records[id] = record }

        return .group(
          Group(id: id, owner: nil, source: source, members: Set(members), content: content))
      }
    }
  }

  /// The applet for a description, from its prepared form when the launch made one. Without one,
  /// the step runs here first, on the main thread. A description whose step or build throws
  /// becomes a placeholder that keeps its bytes.
  static func applet(
    for description: AppletDescription, prepared: PreparedApplet?, restorers: AppletRestorers
  ) -> (applet: any Applet, isPlaceholder: Bool) {
    do {
      return (try (prepared ?? restorers.prepare(description)).build(), false)
    } catch {
      return (PlaceholderApplet(keeping: description, reason: reason(for: error)), true)
    }
  }

  private static func reason(for error: any Error) -> String {
    switch error as? AppletRestoreError {
    case .newerVersion?:
      return "It was saved by a newer version of uniterm. It is kept as it was."

    case .wrongType?, .unsupported?:
      return "This version of uniterm does not know how to open it. It is kept as it was."

    case .corrupt?:
      return "Its saved state is damaged. It is kept as it was."

    case nil:
      return "\(error). It is kept as it was."
    }
  }
}
