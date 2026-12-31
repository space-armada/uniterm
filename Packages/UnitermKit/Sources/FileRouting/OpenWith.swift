import AppletKit
import Foundation

/// The saved "Open With" choices: one defaults key that holds a dictionary from an exact type
/// identifier to an applet type ID.
///
/// A read never writes. Each entry decodes on its own, so a corrupt or unknown entry is left out of
/// routing and stays on disk exactly as it was. The chooser still sees that the entry exists, and
/// can clear or replace it by its type. An older build ignores the key and keeps it. Only
/// the user's chooser changes an entry, and the writers below are file-private to this file, where
/// `OpenWithModel` is the only caller. No controller, script, or other module can reach them.
///
/// A rule for every writer, in every build: the key always holds a dictionary from a type to a
/// value. A build that needs another shape for the whole value takes a new defaults key. Builds
/// that predate this rule replace a value that is not a dictionary when they save. Only the rule
/// keeps a newer shape safe from them.
///
/// When the key holds anything else, no entry can be read, and the store writes nothing. A save
/// reports that it wrote nothing, and the value stays exactly as stored. Writing nothing is safe
/// for a newer build's value and for a damaged one.
public final class SavedChoiceStore: @unchecked Sendable {
  public static let defaultsKey = "openWithChoices"

  private let defaults: UserDefaults

  public init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  /// True when the key holds a value that is not a dictionary. Every kind of value counts.
  public var wholeValueIsUnreadable: Bool {
    defaults.object(forKey: Self.defaultsKey) != nil
      && defaults.dictionary(forKey: Self.defaultsKey) == nil
  }

  /// The sentence that every notice of an unreadable whole value carries. The chooser and the
  /// status line both use it, so the two cannot drift apart.
  public static let unreadableWholeValueSentence =
    "This version of uniterm cannot read what is stored for saved Open With choices."

  /// The entries that decode. A whole value that is not a dictionary yields none, and stays.
  public func choices() -> [String: String] {
    guard let stored = defaults.dictionary(forKey: Self.defaultsKey) else { return [:] }

    var decoded: [String: String] = [:]

    for (type, applet) in stored {
      if !type.isEmpty, let applet = applet as? String, !applet.isEmpty {
        decoded[type] = applet
      }
    }

    return decoded
  }

  /// True when anything is stored for the exact type, of any kind. That includes a value
  /// `choices()` leaves out, such as an empty string or a record this build cannot read.
  ///
  /// It reports presence only, never the value. Routing reads `choices()`, so it never acts on
  /// such a value.
  public func hasEntry(forType type: String) -> Bool {
    defaults.dictionary(forKey: Self.defaultsKey)?[type] != nil
  }

  /// Sets one entry and leaves every other entry, valid or not, as stored. Returns false, and
  /// writes nothing, when the whole value is not a dictionary. The check runs at save time, so a
  /// value that changed after the chooser opened is still left alone.
  fileprivate func save(_ appletTypeID: String, forType type: String) -> Bool {
    var stored: [String: Any] = [:]

    if defaults.object(forKey: Self.defaultsKey) != nil {
      guard let dictionary = defaults.dictionary(forKey: Self.defaultsKey) else { return false }

      stored = dictionary
    }

    stored[type] = appletTypeID
    defaults.set(stored, forKey: Self.defaultsKey)
    return true
  }

  /// Removes one entry and leaves every other entry as stored.
  fileprivate func clear(type: String) {
    guard var stored = defaults.dictionary(forKey: Self.defaultsKey), stored[type] != nil else {
      return
    }

    stored[type] = nil
    defaults.set(stored, forKey: Self.defaultsKey)
  }
}

/// What the "Open With" chooser holds for one file: the applets that can open it, the one picked,
/// and whether to remember the pick for the file's exact type.
@MainActor
public final class OpenWithModel {
  public let file: URL
  public let type: String

  /// Every applet that declares the file's type, or its extension's types when none declares its
  /// own. The likeliest comes first.
  public let candidates: [AppletTypeDeclaration]

  /// The applet type ID the user picked.
  public var selection: String

  /// Whether the user asked to save the pick for the file's exact type.
  public var alwaysUse = false

  /// The applet type ID saved for the exact type, when it is one of the candidates.
  public private(set) var savedAppletTypeID: String?

  private let store: SavedChoiceStore

  /// A dynamic type names one extension and not a kind of file, so a choice saved for it would
  /// match nothing else and clutter the store.
  private var isDynamicType: Bool { type.hasPrefix("dyn.") }

  /// False for a dynamic type, and while the whole stored value is one this build cannot read.
  public var canSaveChoice: Bool { !isDynamicType && !store.wholeValueIsUnreadable }

  public init?(
    file: URL, type: String, candidates: [AppletTypeDeclaration], store: SavedChoiceStore
  ) {
    guard let first = candidates.first else { return nil }

    self.file = file
    self.type = type
    self.candidates = candidates
    self.store = store

    let saved = store.choices()[type]
    savedAppletTypeID = candidates.first { $0.typeID == saved }?.typeID
    selection = savedAppletTypeID ?? first.typeID
  }

  /// What is stored for the exact type, as this build sees it.
  public enum StoredChoice: Equatable, Sendable {
    case none

    /// A choice that names one of the candidates. Routing follows it.
    case used

    /// A value this build cannot read, or a choice for an applet this build lacks or that is no
    /// longer a candidate. Routing ignores it, and the store keeps it as it is.
    case unused

    /// The whole value under the key is not a dictionary, so no entry for any type can be read.
    /// The store keeps it as it is and saves nothing while it is there.
    case wholeValueUnreadable
  }

  /// Read from the store each time, so a chooser built after a save or a clear sees the change.
  public var storedChoice: StoredChoice {
    if store.wholeValueIsUnreadable { return .wholeValueUnreadable }

    guard store.hasEntry(forType: type) else { return .none }

    let readable = store.choices()[type]
    return candidates.contains { $0.typeID == readable } ? .used : .unused
  }

  /// Settles the pick. Returns the applet type ID to open the file with, and what became of the
  /// save.
  ///
  /// A save is attempted whenever the user asked for one. The store decides at that moment
  /// whether it can write. The store's answer decides between saved and not saved. A dynamic type
  /// never saves.
  public func confirm() -> OpenWithOutcome {
    guard alwaysUse, !isDynamicType else {
      return .open(appletTypeID: selection, save: .notRequested)
    }

    guard store.save(selection, forType: type) else {
      return .open(appletTypeID: selection, save: .wroteNothing)
    }

    savedAppletTypeID = selection
    return .open(appletTypeID: selection, save: .saved)
  }

  /// Forgets the saved choice for the exact type. The next open follows the rank again.
  public func clearSavedChoice() {
    store.clear(type: type)
    savedAppletTypeID = nil
  }
}
