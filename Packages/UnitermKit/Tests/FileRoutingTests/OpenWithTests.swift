import AppKit
import AppletKit
import DefaultsTestSupport
import XCTest

@testable import FileRouting

/// Proves the saved-choice store and the chooser model against an isolated defaults suite. The
/// rule that no controller or script can write a choice is structural: the writers are
/// file-private. A test cannot prove a call fails to compile, so it proves what the store does
/// with entries it did not write.
@MainActor
final class OpenWithTests: XCTestCase {
  private var testDefaults: TestDefaults!
  private var defaults: UserDefaults!
  private var store: SavedChoiceStore!

  private let key = SavedChoiceStore.defaultsKey
  private let type = "com.example.geojson"
  private let candidates = [
    applet("map", [("com.example.geojson", .alternate)]),
    applet("data", [("public.text", .owner)]),
  ]

  override func setUp() async throws {
    testDefaults = TestDefaults(prefix: "uniterm-openwith")
    defaults = testDefaults.defaults
    store = SavedChoiceStore(defaults: defaults)

    let testDefaults = testDefaults!
    addTeardownBlock { testDefaults.discard() }
  }

  private func model() throws -> OpenWithModel {
    try XCTUnwrap(
      OpenWithModel(
        file: URL(fileURLWithPath: "/tmp/a.geojson"), type: type, candidates: candidates,
        store: store))
  }

  /// Catches a chooser that does not save the pick, or saves it under the wrong type.
  func testASavedChoiceRoundTripsThroughTheStore() throws {
    let first = try model()
    first.selection = "data"
    first.alwaysUse = true

    XCTAssertEqual(first.confirm(), .open(appletTypeID: "data", save: .saved))
    XCTAssertEqual(store.choices(), [type: "data"])

    let second = try model()
    XCTAssertEqual(second.savedAppletTypeID, "data")
    XCTAssertEqual(second.selection, "data")
  }

  /// Catches a pick that saves when the user did not ask.
  func testAPickWithoutAlwaysUseSavesNothing() throws {
    let chooser = try model()
    chooser.selection = "data"

    XCTAssertEqual(chooser.confirm(), .open(appletTypeID: "data", save: .notRequested))
    XCTAssertNil(defaults.object(forKey: key))
  }

  /// Catches a clear that leaves the entry, and one that disturbs other entries.
  func testClearingRemovesOnlyThatEntry() throws {
    defaults.set([type: "map", "public.json": "data"], forKey: key)

    let chooser = try model()
    XCTAssertEqual(chooser.storedChoice, .used)

    chooser.clearSavedChoice()

    XCTAssertEqual(store.choices(), ["public.json": "data"])
    XCTAssertNil(chooser.savedAppletTypeID)
  }

  /// Catches a store that drops or rewrites entries it cannot decode. An older or newer build owns
  /// those entries, and a read must never write.
  func testCorruptAndUnknownEntriesAreIgnoredAndKeptOnDisk() throws {
    let stored: [String: Any] = [
      "public.json": "data", "public.text": 42, "": "map", "public.data": "",
      "public.xml": ["nested": "value"], "com.example.future": "applet-from-the-future",
    ]
    defaults.set(stored, forKey: key)

    XCTAssertEqual(
      store.choices(), ["public.json": "data", "com.example.future": "applet-from-the-future"])
    XCTAssertEqual(defaults.dictionary(forKey: key)?.count, stored.count)

    let chooser = try model()
    chooser.selection = "data"
    chooser.alwaysUse = true
    _ = chooser.confirm()

    let after = try XCTUnwrap(defaults.dictionary(forKey: key))
    XCTAssertEqual(after.count, stored.count + 1)
    XCTAssertEqual(after["public.text"] as? Int, 42)
    XCTAssertEqual((after["public.xml"] as? [String: String])?["nested"], "value")
  }

  /// Catches a store that crashes or rewrites when the key holds something that is not a
  /// dictionary.
  func testAValueThatIsNotADictionaryReadsAsEmptyAndStays() {
    defaults.set("garbage", forKey: key)

    XCTAssertEqual(store.choices(), [:])
    XCTAssertEqual(defaults.string(forKey: key), "garbage")
  }

  /// Catches a stale choice that cannot be cleared because its applet is gone.
  func testAStoredChoiceNamingAMissingAppletCanStillBeCleared() throws {
    defaults.set([type: "gone"], forKey: key)

    let chooser = try model()
    XCTAssertNil(chooser.savedAppletTypeID)
    XCTAssertEqual(chooser.storedChoice, .unused)
    XCTAssertEqual(chooser.selection, "map")

    chooser.clearSavedChoice()
    XCTAssertEqual(store.choices(), [:])
  }

  func testNoCandidatesMeansNoChooser() {
    XCTAssertNil(
      OpenWithModel(file: URL(fileURLWithPath: "/a"), type: type, candidates: [], store: store))
  }

  func testADynamicTypeCannotBeSaved() throws {
    let chooser = try XCTUnwrap(
      OpenWithModel(
        file: URL(fileURLWithPath: "/a.zzz"), type: "dyn.age80", candidates: candidates,
        store: store))
    chooser.alwaysUse = true
    XCTAssertEqual(chooser.confirm(), .open(appletTypeID: "map", save: .notRequested))

    XCTAssertNil(defaults.object(forKey: key))
  }

  // MARK: Alert

  /// Catches a chooser that lacks a way to clear, or offers one when there is nothing to clear.
  func testTheAlertOffersClearOnlyWhenAChoiceIsStored() throws {
    let plain = OpenWithChooser(model: try model()).makeAlert()
    XCTAssertEqual(plain.buttons.map(\.title), ["Open", "Cancel"])

    defaults.set([type: "map"], forKey: key)
    let stored = OpenWithChooser(model: try model()).makeAlert()
    XCTAssertEqual(stored.buttons.map(\.title), ["Open", "Cancel", "Clear Saved Choice"])
  }

  /// Catches a chooser whose list differs from the applets that declare the type.
  func testTheAlertListsEveryCandidate() throws {
    let alert = OpenWithChooser(model: try model()).makeAlert()
    let stack = try XCTUnwrap(alert.accessoryView as? NSStackView)
    let popUp = try XCTUnwrap(stack.views.first as? NSPopUpButton)

    XCTAssertEqual(popUp.itemTitles, ["Map", "Data"])
  }

  // MARK: A stored choice this build does not use

  private static let unusedLine = [
    "A choice is saved for this file type.",
    "This version of uniterm does not use it.",
    "It is kept as it is until you change it.",
  ]

  private static let removedBySavingOrClearing =
    "Clearing it or saving a new choice removes it for every version of uniterm."

  private static let removedByClearing = "Clearing it removes it for every version of uniterm."

  private func alert(type: String = "com.example.geojson") throws -> NSAlert {
    let model = try XCTUnwrap(
      OpenWithModel(
        file: URL(fileURLWithPath: "/tmp/a.geojson"), type: type, candidates: candidates,
        store: store))

    return OpenWithChooser(model: model).makeAlert()
  }

  private func assertLine(
    _ alert: NSAlert, shown: Bool, _ label: String, file: StaticString = #filePath,
    line: UInt = #line
  ) {
    let text = alert.informativeText

    for sentence in Self.unusedLine + [Self.removedBySavingOrClearing] {
      XCTAssertEqual(
        text.contains(sentence), shown, "\(label): \(sentence) in \(text)", file: file, line: line)
    }

    XCTAssertFalse(text.localizedCaseInsensitiveContains("newer"), label, file: file, line: line)
    XCTAssertTrue(
      text.hasPrefix("Pick the applet that opens this file."), label, file: file, line: line)
  }

  /// Catches a chooser that hides a stored value it cannot read. Every kind of value, an empty
  /// string included, offers Clear Saved Choice, and the clear removes only that entry.
  func testAValueOfAnyKindStoredForTheTypeOffersClear() throws {
    let values: [(String, Any)] = [
      ("a number", 42), ("an empty string", ""), ("a dictionary", ["applet": "map"]),
      ("data", Data([1, 2, 3])), ("a list", ["map"]), ("a bool", true),
    ]

    for (label, value) in values {
      defaults.set([type: value, "public.json": "data"], forKey: key)

      XCTAssertEqual(
        try alert().buttons.map(\.title), ["Open", "Cancel", "Clear Saved Choice"], label)

      let chooser = OpenWithChooser(model: try model())
      XCTAssertEqual(chooser.settle(.alertThirdButtonReturn), .clearedSavedChoice, label)

      let after = try XCTUnwrap(defaults.dictionary(forKey: key), label)
      XCTAssertEqual(Set(after.keys), ["public.json"], label)
    }
  }

  /// Catches a line that is missing where this build will not use the stored choice, or shown
  /// where it will or where nothing is stored. An applet that stopped declaring the type looks
  /// the same to the chooser as a missing one. `RoutedOpenerTests` proves that case through the
  /// router's candidates.
  func testTheAlertSaysWhenTheStoredChoiceIsNotUsed() throws {
    assertLine(try alert(), shown: false, "none stored")

    let unused: [(String, Any)] = [
      ("not a string", 42), ("an empty string", ""), ("a missing applet", "gone"),
    ]

    for (label, value) in unused {
      defaults.set([type: value], forKey: key)
      assertLine(try alert(), shown: true, label)
    }

    defaults.set([type: "map"], forKey: key)
    assertLine(try alert(), shown: false, "a choice in use")
    XCTAssertEqual(try alert().buttons.map(\.title).last, "Clear Saved Choice")
  }

  /// Catches a line for a dynamic type that offers saving as a way out, when no choice can be
  /// saved for it, and an open that writes over the stored value.
  func testTheLineForADynamicTypeOffersOnlyClearingAndAnOpenLeavesTheValue() throws {
    let dynamic = "dyn.age80"
    defaults.set([dynamic: 42, type: "map"], forKey: key)

    let text = try alert(type: dynamic).informativeText
    for sentence in Self.unusedLine + [Self.removedByClearing] {
      XCTAssertTrue(text.contains(sentence), "\(sentence) missing from \(text)")
    }
    XCTAssertFalse(text.contains("saving a new choice"), text)

    let model = try XCTUnwrap(
      OpenWithModel(
        file: URL(fileURLWithPath: "/a.zzz"), type: dynamic, candidates: candidates,
        store: store))
    let chooser = OpenWithChooser(model: model)
    let alert = chooser.makeAlert()
    let stack = try XCTUnwrap(alert.accessoryView as? NSStackView)
    let checkbox = try XCTUnwrap(stack.views.last as? NSButton)
    checkbox.state = .on

    XCTAssertEqual(
      chooser.settle(.alertFirstButtonReturn), .open(appletTypeID: "map", save: .notRequested))

    let after = try XCTUnwrap(defaults.dictionary(forKey: key))
    XCTAssertEqual(after[dynamic] as? Int, 42)
    XCTAssertEqual(after[type] as? String, "map")
    XCTAssertEqual(after.count, 2)
  }

  /// Every kind of value UserDefaults stores, so a save or a clear that rewrites another entry
  /// shows up as a changed value.
  private func storeEveryKind() -> [String: Any] {
    let stored: [String: Any] = [
      type: 42,
      "public.json": "data",
      "public.text": "",
      "public.xml": ["nested": ["deeper": 1.5]],
      "public.data": Data([0, 255, 7]),
      "public.list": ["a", 2, false],
      "public.date": Date(timeIntervalSinceReferenceDate: 12_345.678),
      "public.real": 0.1,
      "public.bool": true,
      "com.example.future": "applet-from-the-future",
    ]
    defaults.set(stored, forKey: key)

    return stored
  }

  private func assertUnchanged(
    _ before: [String: Any], except changed: String, file: StaticString = #filePath,
    line: UInt = #line
  ) throws {
    let after = try XCTUnwrap(defaults.dictionary(forKey: key), file: file, line: line)

    for (entry, value) in before where entry != changed {
      XCTAssertEqual(
        after[entry] as? NSObject, value as? NSObject, "\(entry) changed", file: file, line: line)
    }

    XCTAssertEqual(
      Set(after.keys).subtracting([changed]), Set(before.keys).subtracting([changed]),
      file: file, line: line)
  }

  /// Catches a save over a value this build cannot read that refuses to write, or that disturbs
  /// another entry of any kind.
  func testSavingOverAValueThisBuildCannotReadKeepsEveryOtherEntryAsStored() throws {
    let before = storeEveryKind()

    let chooser = try model()
    chooser.selection = "data"
    chooser.alwaysUse = true
    XCTAssertEqual(chooser.confirm(), .open(appletTypeID: "data", save: .saved))

    XCTAssertEqual(defaults.dictionary(forKey: key)?[type] as? String, "data")
    try assertUnchanged(before, except: type)
  }

  /// Catches a clear that disturbs another entry of any kind.
  func testClearingOneChoiceKeepsEveryOtherEntryAsStored() throws {
    let before = storeEveryKind()

    try model().clearSavedChoice()

    XCTAssertNil(defaults.dictionary(forKey: key)?[type])
    try assertUnchanged(before, except: type)
  }

  // MARK: A whole value that is not a dictionary

  /// Every kind of value UserDefaults stores, apart from a dictionary.
  private static let wholeValues: [(String, Any)] = [
    ("a string", "garbage"), ("a number", 42), ("a list", ["public.json", "data"]),
    ("data", Data([0, 255, 7])), ("a bool", true),
    ("a date", Date(timeIntervalSinceReferenceDate: 12_345.678)),
  ]

  /// The stored value as a serialized property list, so `true` and `1` compare unequal.
  private func storedBytes() throws -> Data {
    let value = try XCTUnwrap(defaults.object(forKey: key))

    return try PropertyListSerialization.data(
      fromPropertyList: [key: value], format: .binary, options: 0)
  }

  /// Catches a save that replaces a whole value this build cannot read with a one-entry
  /// dictionary, or that reports such a save as done. The value may be a newer build's or a
  /// damaged one, and a build cannot tell which.
  func testASaveLeavesAWholeValueThatIsNotADictionaryExactlyAsStored() throws {
    for (label, value) in Self.wholeValues {
      defaults.set(value, forKey: key)
      let before = try storedBytes()

      let chooser = try model()
      chooser.selection = "data"
      chooser.alwaysUse = true

      XCTAssertEqual(chooser.confirm(), .open(appletTypeID: "data", save: .wroteNothing), label)
      XCTAssertEqual(try storedBytes(), before, label)
      XCTAssertNil(chooser.savedAppletTypeID, label)
    }
  }

  /// Catches a save that trusts what the store held when the chooser opened. Another process
  /// writes a value this build cannot read while the chooser is up, with the checkbox on. Open
  /// leaves that value and reports nothing saved.
  func testAValueThatBecomesUnreadableAfterTheChooserOpensIsNotReportedAsSaved() throws {
    defaults.set(["public.json": "data"], forKey: key)

    let model = try model()
    let chooser = OpenWithChooser(model: model)
    let alert = chooser.makeAlert()
    let checkbox = try XCTUnwrap((alert.accessoryView as? NSStackView)?.views.last as? NSButton)
    XCTAssertTrue(checkbox.isEnabled)
    checkbox.state = .on

    defaults.set("garbage", forKey: key)
    let before = try storedBytes()

    XCTAssertEqual(
      chooser.settle(.alertFirstButtonReturn), .open(appletTypeID: "map", save: .wroteNothing))
    XCTAssertEqual(try storedBytes(), before)
    XCTAssertNil(model.savedAppletTypeID)
  }

  /// Catches a per-type Clear or line offered while the whole value is not a dictionary, a
  /// checkbox left on or enabled, and a missing or wrong whole-value line. No entry can be read
  /// then, so no per-type action applies, and the line names no build that could read the value.
  func testAWholeValueThatIsNotADictionaryTurnsOffSavingAndSaysSo() throws {
    for (label, value) in Self.wholeValues {
      defaults.set(value, forKey: key)

      let model = try model()
      model.alwaysUse = true
      XCTAssertEqual(model.storedChoice, .wholeValueUnreadable, label)
      XCTAssertFalse(model.canSaveChoice, label)

      let alert = OpenWithChooser(model: model).makeAlert()
      XCTAssertEqual(alert.buttons.map(\.title), ["Open", "Cancel"], label)
      assertLine(alert, shown: false, label)

      let checkbox = try XCTUnwrap(
        (alert.accessoryView as? NSStackView)?.views.last as? NSButton, label)
      XCTAssertEqual(checkbox.state, .off, label)
      XCTAssertFalse(checkbox.isEnabled, label)

      let text = alert.informativeText
      let sentences = [
        "This version of uniterm cannot read what is stored for saved Open With choices.",
        "It is kept as it is.",
        "No choice can be saved while it is there.",
      ]

      for sentence in sentences {
        XCTAssertTrue(text.contains(sentence), "\(label): \(sentence) missing from \(text)")
      }

      for word in ["newer", "older", "other version", "defaults"] {
        XCTAssertFalse(text.localizedCaseInsensitiveContains(word), "\(label): \(word) in \(text)")
      }
    }
  }

  /// Catches a whole-value line or a disabled checkbox shown for a dictionary, which this build
  /// can still save into.
  func testADictionaryStillSavesAndShowsNoWholeValueLine() throws {
    defaults.set(["public.json": "data"], forKey: key)

    let model = try model()
    XCTAssertTrue(model.canSaveChoice)
    XCTAssertEqual(model.storedChoice, .none)

    let alert = OpenWithChooser(model: model).makeAlert()
    XCTAssertFalse(alert.informativeText.contains("cannot read what is stored"))

    model.selection = "data"
    model.alwaysUse = true
    XCTAssertEqual(model.confirm(), .open(appletTypeID: "data", save: .saved))
    XCTAssertEqual(model.savedAppletTypeID, "data")
    XCTAssertEqual(store.choices(), ["public.json": "data", type: "data"])
  }

  func testSettlingMapsEachButtonToItsOutcome() throws {
    let model = try model()
    let chooser = OpenWithChooser(model: model)

    XCTAssertEqual(chooser.settle(.alertSecondButtonReturn), .cancelled)
    XCTAssertEqual(
      chooser.settle(.alertFirstButtonReturn), .open(appletTypeID: "map", save: .notRequested))

    defaults.set([type: "map"], forKey: key)
    XCTAssertEqual(chooser.settle(.alertThirdButtonReturn), .clearedSavedChoice)
    XCTAssertEqual(store.choices(), [:])
  }
}
