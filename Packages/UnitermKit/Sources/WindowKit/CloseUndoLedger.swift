import AppletKit
import Foundation
import LayoutKit
import PaneModel

/// How many closes a window remembers.
public struct CloseUndoPolicy: Sendable, Equatable {
  public var stackDepth: Int

  public init(stackDepth: Int) {
    self.stackDepth = stackDepth
  }

  public static let standard = CloseUndoPolicy(stackDepth: 20)
}

/// A closed pane, as undo needs it: where it sat, and what it was. The pane's applet is gone.
struct ClosedPane: Equatable {
  /// Where the close falls among every close of the window, tabs included. The window issues it.
  let stamp: UInt64
  let placement: PanePlacement
  let description: AppletDescription
  let title: String

  /// The description's restore value, prepared off the main thread since the pane closed. Entries
  /// are values, and their copies share this box. The ledger drops it with the entry.
  let preparation: ClosePreparation

  /// The pane's exec declaration, with no environment value. A reopened pane gets it back inert,
  /// and runs nothing until the user chooses Run.
  var exec: ExecDeclaration? = nil

  /// The control a save would have written for the pane when it closed, with any bytes it held
  /// from a file. A reopened pane shows its mode and writes its bytes, and gets no live mode.
  var control: SavedPaneControl? = nil

  /// The node bytes a stand-in pane kept. A reopen makes a stand-in from them again, never an
  /// applet from the description.
  var kept: KeptNode? = nil

  static func == (left: ClosedPane, right: ClosedPane) -> Bool {
    left.stamp == right.stamp && left.placement == right.placement
      && left.description == right.description && left.title == right.title
      && left.preparation === right.preparation && left.exec == right.exec
      && left.control == right.control && left.kept == right.kept
  }
}

/// One window's stack of closed panes, newest last.
///
/// Reopening opens a new pane from an entry. The pane gets a new ID, since the closed pane's ID is
/// retired. The window picks the entry by stamp, because a newer close may be a tab.
struct CloseUndoLedger {
  let policy: CloseUndoPolicy

  /// Oldest first.
  private(set) var entries: [ClosedPane] = []

  init(policy: CloseUndoPolicy) {
    self.policy = policy
  }

  /// Adds a close. The oldest entries drop when the stack is deeper than the policy.
  mutating func push(_ closed: ClosedPane) {
    entries.append(closed)

    if entries.count > policy.stackDepth {
      entries.removeFirst(entries.count - policy.stackDepth)
    }
  }

  /// Removes the entry with this stamp and leaves the others where they are.
  mutating func remove(stamp: UInt64) {
    entries.removeAll { $0.stamp == stamp }
  }

  mutating func removeAll() {
    entries = []
  }
}
