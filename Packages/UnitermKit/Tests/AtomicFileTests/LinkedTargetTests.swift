import Foundation
import XCTest

@testable import AtomicFile

/// A save whose chosen name is a symbolic link. Each test names the regression it would catch.
///
/// A test cannot make a link that another user owns, and no volume here refuses to open one, so both
/// are said through `LinkSystem`. These cannot show what a network share answers.
final class LinkedTargetTests: XCTestCase {
  private var folder: URL!

  override func setUpWithError() throws {
    folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("linked-target-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: folder)
  }

  private func url(_ name: String) -> URL { folder.appendingPathComponent(name) }

  private func file(_ name: String, _ contents: String) throws -> URL {
    try Data(contents.utf8).write(to: url(name))

    return url(name)
  }

  /// A link at `name` whose text is `text`, as typed, so a relative one stays relative.
  private func link(_ name: String, to text: String) throws -> URL {
    try FileManager.default.createSymbolicLink(
      atPath: url(name).path, withDestinationPath: text)

    return url(name)
  }

  private func retarget(_ link: URL, to text: String) throws {
    try FileManager.default.removeItem(at: link)
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: text)
  }

  private func text(of link: URL) -> String? {
    try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)
  }

  private func contents(_ name: String) -> String? {
    try? String(contentsOf: url(name), encoding: .utf8)
  }

  private func leftovers() throws -> [String] {
    try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter {
      $0.contains(".uniterm-")
    }
  }

  private func save(
    _ text: String = "new", to url: URL, over expected: FileReplacement.Expected
  ) -> Result<Void, any Error> {
    FileReplacement.writeSynchronously(Data(text.utf8), to: url, over: expected)
  }

  /// The words of the refusal, or nil when the save went ahead.
  private func refusal(_ result: Result<Void, any Error>) -> String? {
    guard case .failure(let error) = result else { return nil }

    return error.localizedDescription
  }

  private func assertChanged(
    _ result: Result<Void, any Error>, appeared: Bool, _ message: String = "", line: UInt = #line
  ) {
    guard case .failure(let error) = result else {
      return XCTFail("the write went ahead \(message)", line: line)
    }

    XCTAssertEqual(
      error as? FileReplacement.TargetChanged, .init(appeared: appeared), "\(error) \(message)",
      line: line)
  }

  // MARK: Following

  /// Catches a save over a link that fails as if the file were missing, or one that puts a plain
  /// file in the link's place. The link leads to a file beside it, to one in another folder, and
  /// through a second link.
  func testASaveOverALinkWritesTheFileItLeadsToAndKeepsTheLink() async throws {
    try FileManager.default.createDirectory(
      at: url("elsewhere"), withIntermediateDirectories: false)

    for (name, path) in [("beside", "beside.txt"), ("far", "elsewhere/far.txt")] {
      _ = try file(path, "old")
      let direct = try link("\(name)-link", to: path)
      let chained = try link("\(name)-chain", to: "\(name)-link")

      for (chosen, content) in [(direct, "one"), (chained, "two")] {
        let expected = await FileReplacement.seen(at: chosen)
        let texts = [text(of: direct), text(of: chained)]

        try save(content, to: chosen, over: expected).get()

        XCTAssertEqual(contents(path), content, chosen.lastPathComponent)
        XCTAssertEqual([text(of: direct), text(of: chained)], texts)
      }
    }

    XCTAssertEqual(try leftovers(), [])
  }

  /// Catches a `..` in a link's text dropped as text, which writes beside the wrong folder. The
  /// text steps out of a folder reached through a link.
  func testADotDotAfterAFolderLinkLeadsWhereTheFileSystemSays() async throws {
    try FileManager.default.createDirectory(
      at: url("real/inner"), withIntermediateDirectories: true)
    _ = try link("shortcut", to: "real/inner")
    let chosen = try link("out", to: "shortcut/../made.txt")

    let expected = await FileReplacement.seen(at: chosen)

    try save(to: chosen, over: expected).get()

    XCTAssertEqual(contents("real/made.txt"), "new")
    XCTAssertNil(contents("made.txt"))
  }

  /// Catches a link to a missing name taken for a free name, or refused.
  func testASaveOverALinkToAMissingNameCreatesTheFile() async throws {
    let chosen = try link("dangling", to: "made.txt")
    let expected = await FileReplacement.seen(at: chosen)

    XCTAssertNotEqual(expected, .nothing)

    try save(to: chosen, over: expected).get()

    XCTAssertEqual(contents("made.txt"), "new")
    XCTAssertEqual(text(of: chosen), "made.txt")
    XCTAssertEqual(try leftovers(), [])
  }

  // MARK: Changes after the look

  /// Catches a link pointed elsewhere after the person agreed, and then followed all the same. The
  /// new place may hold a file or nothing.
  func testALinkPointedElsewhereAfterTheLookIsAChange() async throws {
    for (first, second) in [("a", "b"), ("a", "missing"), ("missing", "a"), ("gone", "other")] {
      let names = ["a": "A", "b": "B"]

      for (name, content) in names { _ = try file(name, content) }

      let chosen = try link("chosen-\(first)-\(second)", to: first)
      let expected = await FileReplacement.seen(at: chosen)

      try retarget(chosen, to: second)

      assertChanged(save(to: chosen, over: expected), appeared: false, "\(first) to \(second)")
      XCTAssertEqual(contents("a"), "A")
      XCTAssertEqual(contents("b"), "B")
      XCTAssertNil(contents("missing"))
      XCTAssertNil(contents("other"))
    }

    XCTAssertEqual(try leftovers(), [])
  }

  /// Catches another program's write to the file a link leads to being overwritten.
  func testAFileChangedOrMadeBehindTheLinkAfterTheLookIsKept() async throws {
    _ = try file("there.txt", "old")

    for (name, appeared) in [("there.txt", false), ("made.txt", true)] {
      let chosen = try link("to-\(name)", to: name)
      let expected = await FileReplacement.seen(at: chosen)

      _ = try file(name, "theirs, longer")

      assertChanged(save(to: chosen, over: expected), appeared: appeared, name)
      XCTAssertEqual(contents(name), "theirs, longer")
    }

    XCTAssertEqual(try leftovers(), [])
  }

  /// Catches a link that appeared after the look being followed, or refused as a missing file.
  func testALinkThatAppearsAfterTheLookIsNotFollowed() async throws {
    _ = try file("target.txt", "old")

    let free = url("free.txt")
    let expected = await FileReplacement.seen(at: free)
    _ = try link("free.txt", to: "target.txt")

    assertChanged(save(to: free, over: expected), appeared: true)

    let read = try link("read.txt", to: "target.txt")

    assertChanged(save(to: read, over: .bytes(Data("old".utf8))), appeared: false)

    let agreed = try file("agreed.txt", "old")
    let seen = await FileReplacement.seen(at: agreed)
    try retarget(agreed, to: "target.txt")

    assertChanged(save(to: agreed, over: seen), appeared: false)

    XCTAssertEqual(contents("target.txt"), "old")
    XCTAssertEqual(try leftovers(), [])
  }

  // MARK: Refusals

  /// Catches a link that cannot lead to a file reported as a file that does not exist.
  func testALinkThatLoopsSaysSo() async throws {
    let chosen = try link("loop.txt", to: "back.txt")
    _ = try link("back.txt", to: "loop.txt")

    for expected in [await FileReplacement.seen(at: chosen), .bytes(Data())] {
      let words = try XCTUnwrap(refusal(save(to: chosen, over: expected)))

      XCTAssertTrue(words.contains("never ends"), words)
    }

    XCTAssertEqual(text(of: chosen), "back.txt")
    XCTAssertEqual(try leftovers(), [])
  }

  /// Catches the same words for a link whose text the file system will not give.
  func testALinkThatCannotBeReadSaysSo() async throws {
    _ = try file("target.txt", "old")

    let chosen = try link("sealed.txt", to: "target.txt")

    XCTAssertEqual(lchmod(chosen.path, 0), 0)

    for expected in [await FileReplacement.seen(at: chosen), .bytes(Data("old".utf8))] {
      let words = try XCTUnwrap(refusal(save(to: chosen, over: expected)))

      XCTAssertTrue(words.contains("could not be read"), words)
    }

    XCTAssertEqual(contents("target.txt"), "old")
    XCTAssertEqual(try leftovers(), [])
  }

  /// Catches a folder made for a link that leads into none, or an error that names the temporary
  /// file.
  func testALinkIntoAMissingFolderSaysSo() async throws {
    for (name, path) in [("deep.txt", "no/such.txt"), ("slash.txt", "nowhere/")] {
      let chosen = try link(name, to: path)
      let expected = await FileReplacement.seen(at: chosen)
      let words = try XCTUnwrap(refusal(save(to: chosen, over: expected)))

      XCTAssertTrue(words.contains("folder that is not there"), words)
      XCTAssertEqual(text(of: chosen), path)
    }

    XCTAssertFalse(FileManager.default.fileExists(atPath: url("no").path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: url("nowhere").path))
  }

  /// Catches a link whose text names a folder written through, or a pipe behind a link replaced.
  func testALinkToAFolderOrAPipeIsRefused() async throws {
    try FileManager.default.createDirectory(at: url("target"), withIntermediateDirectories: false)
    XCTAssertEqual(mkfifo(url("pipe").path, 0o600), 0)

    for (name, path, said) in [
      ("plain", "target", "folder"), ("slashed", "target/", "folder"), ("dotted", ".", "folder"),
      ("piped", "pipe", "not a file"),
    ] {
      let chosen = try link(name, to: path)
      let expected = await FileReplacement.seen(at: chosen)
      let words = try XCTUnwrap(refusal(save(to: chosen, over: expected)), name)

      XCTAssertTrue(words.contains(said), "\(name): \(words)")
      XCTAssertEqual(text(of: chosen), path)
    }

    var status = stat()

    XCTAssertEqual(lstat(url("pipe").path, &status), 0)
    XCTAssertEqual(status.st_mode & S_IFMT, S_IFIFO)
    XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: url("target").path), [])
    XCTAssertEqual(try leftovers(), [])
  }

  // MARK: Another user's link

  private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool { lock.withLock { value } }

    func set() { lock.withLock { value = true } }
  }

  /// Says that the links named belong to another user.
  private func foreign(
    _ names: Set<String>, from: Flag? = nil, opens: Bool = true
  ) -> FileReplacement.LinkSystem {
    var links = FileReplacement.LinkSystem()

    links.owner = { path, status in
      let isForeign = names.contains((path as NSString).lastPathComponent) && from?.isSet != false

      return isForeign ? status.st_uid + 1 : status.st_uid
    }

    if !opens { links.open = { _ in -1 } }

    return links
  }

  private func save(
    to url: URL, over expected: FileReplacement.Expected, links: FileReplacement.LinkSystem,
    replacingIf mayReplace: () -> Bool = { true }, filled: () -> Void = {}
  ) -> Result<Void, any Error> {
    FileReplacement.writeSynchronously(
      to: url, over: expected, replacingIf: mayReplace, links: links
    ) { handle in
      filled()
      try handle.write(contentsOf: Data("new".utf8))
    }
  }

  /// Catches a save steered by another user's link, at the chosen name or further along the chain,
  /// whether the volume opens links or not. Nothing is put in the folder the link leads to.
  func testAnotherUsersLinkAnywhereInTheChainIsRefused() throws {
    _ = try file("target.txt", "old")
    let second = try link("second", to: "target.txt")
    let first = try link("first", to: "second")

    for opens in [true, false] {
      for owned in ["first", "second"] {
        for chosen in owned == "first" ? [first] : [first, second] {
          let links = foreign([owned], opens: opens)
          var filled = false

          let result = save(
            to: chosen, over: FileReplacement.look(at: chosen, reading: links), links: links,
            filled: { filled = true })

          guard case .failure(let error) = result else { return XCTFail("\(owned) was followed") }

          XCTAssertTrue(error is FileReplacement.AnotherUsersLink, "\(owned), \(opens): \(error)")
          XCTAssertFalse(filled, "the new file was written before the owner was checked")
          XCTAssertEqual(contents("target.txt"), "old")
        }
      }
    }

    XCTAssertEqual(try leftovers(), [])
  }

  /// Catches an owner checked only before the new file is made, and not again under the lock.
  func testALinkThatBecomesAnotherUsersDuringTheSaveIsRefused() throws {
    _ = try file("target.txt", "old")
    let chosen = try link("chosen", to: "target.txt")
    let taken = Flag()
    let links = foreign(["chosen"], from: taken)

    let result = save(
      to: chosen, over: FileReplacement.look(at: chosen, reading: links), links: links,
      replacingIf: {
        taken.set()
        return true
      })

    guard case .failure(let error) = result else { return XCTFail("the link was followed") }

    XCTAssertTrue(error is FileReplacement.AnotherUsersLink, "\(error)")
    XCTAssertEqual(contents("target.txt"), "old")
    XCTAssertEqual(try leftovers(), [])
  }

  /// Catches a write through a link, by a caller that read the file, which replaces other bytes
  /// than those, or which does not write the bytes it read.
  func testAWriteThroughALinkOverReadBytesReplacesOnlyThose() throws {
    _ = try file("target.txt", "old")
    let chosen = try link("chosen", to: "target.txt")
    let links = foreign([])

    guard case .link(let seen) = FileReplacement.look(at: chosen, reading: links) else {
      return XCTFail("the link was not seen as one")
    }

    let other = save(to: chosen, over: .through(seen, .bytes(Data("other".utf8))), links: links)

    guard case .failure(let error) = other else { return XCTFail("other bytes were replaced") }

    XCTAssertTrue(error is FileReplacement.TargetChanged, "\(error)")
    XCTAssertEqual(contents("target.txt"), "old")

    try save(to: chosen, over: .through(seen, .bytes(Data("old".utf8))), links: links).get()

    XCTAssertEqual(contents("target.txt"), "new")
    XCTAssertEqual(text(of: chosen), "target.txt")
    XCTAssertEqual(try leftovers(), [])
  }

  // MARK: A volume that will not open a link

  /// Catches a save refused because the volume opens no link, though the link can be read.
  func testALinkTheVolumeWillNotOpenIsReadByName() throws {
    _ = try file("target.txt", "old")
    let chosen = try link("chosen", to: "target.txt")
    let links = foreign([], opens: false)

    try save(to: chosen, over: FileReplacement.look(at: chosen, reading: links), links: links).get()

    XCTAssertEqual(contents("target.txt"), "new")
    XCTAssertEqual(text(of: chosen), "target.txt")
    XCTAssertEqual(try leftovers(), [])
  }

  /// Catches an owner and a text taken from two different links, when one is swapped for another
  /// while it is read by name.
  func testALinkSwappedWhileItIsReadByNameIsNotFollowed() throws {
    _ = try file("target.txt", "old")
    _ = try file("theirs.txt", "old")

    let chosen = try link("chosen", to: "target.txt")
    var links = foreign([], opens: false)
    let seen = FileReplacement.look(at: chosen, reading: links)
    let read = links.readLink

    links.readLink = { path in
      try? FileManager.default.removeItem(atPath: path)
      try? FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: "theirs.txt")

      return read(path)
    }

    assertChanged(save(to: chosen, over: seen, links: links), appeared: false)
    XCTAssertEqual(contents("target.txt"), "old")
    XCTAssertEqual(contents("theirs.txt"), "old")
    XCTAssertEqual(try leftovers(), [])
  }

  // MARK: The file behind the link

  /// Catches a file behind a link that the user may not write being replaced, or refused in words
  /// that say nothing of that.
  func testAReadOnlyFileBehindALinkIsRefused() async throws {
    let target = try file("read-only.txt", "old")
    try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: target.path)
    let chosen = try link("to-read-only", to: "read-only.txt")

    let expected = await FileReplacement.seen(at: chosen)
    let words = try XCTUnwrap(refusal(save(to: chosen, over: expected)))

    XCTAssertTrue(words.contains("may not write"), words)
    XCTAssertEqual(contents("read-only.txt"), "old")
    XCTAssertEqual(try leftovers(), [])
  }
}
