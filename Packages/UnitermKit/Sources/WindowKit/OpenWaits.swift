import BrowserModel
import Foundation

/// The files one open asked for, and how to ask for some of them again. A Try Again runs it once
/// for every file of the open that failed, so a batch comes back as a batch.
@MainActor
final class RetryGroup {
  let order: [URL]
  let run: @MainActor ([URL]) -> Void

  init(order: [URL], run: @escaping @MainActor ([URL]) -> Void) {
    self.order = order
    self.run = run
  }
}

/// The files a window waits to open, those it could not check, and those that wait for the user to
/// pick an applet. It holds the same three of the downloads to show in Finder, apart from the
/// opens, so the buttons of one never touch the other. The window's banner shows them.
@MainActor
final class OpenWaits {
  struct Waiting {
    let id: UInt64
    let name: String

    /// The quoted name of the file's drive, or nil where none is known.
    var drive: String?
    let cancel: @MainActor () -> Void
  }

  struct Unchecked {
    let file: URL
    let reason: String
    let group: RetryGroup
  }

  struct Ready {
    let id: UInt64
    let file: URL
    let button: String
    let choose: @MainActor () -> Void

    /// Set for a question a program's call waits on. It runs when the banner lets go of the file
    /// without asking.
    let withdraw: (@MainActor () -> Void)?
  }

  /// A download being looked for, to be shown in Finder. It has a row only once it is late.
  struct Revealing {
    let id: UInt64
    let file: URL

    /// The quoted name of the file's drive, or nil where none is known.
    var drive: String?
    var isShown = false
    let cancel: @MainActor () -> Void
  }

  struct Unrevealed {
    let file: URL
    let reason: String
    let retry: @MainActor () -> Void
  }

  /// A download found after the user moved on, which waits for them to ask for Finder.
  struct Found {
    let file: URL
    let show: @MainActor () -> Void
  }

  private(set) var revealing: [Revealing] = []
  private(set) var unrevealed: [Unrevealed] = []
  private(set) var found: [Found] = []
  private(set) var waiting: [Waiting] = []
  private(set) var unchecked: [Unchecked] = []
  private(set) var ready: [Ready] = []
  private var lastID: UInt64 = 0

  var onChange: (() -> Void)?

  /// Runs when the user dismisses what the banner holds.
  var onDismiss: (() -> Void)?

  var isEmpty: Bool {
    waiting.isEmpty && unchecked.isEmpty && ready.isEmpty && shownRevealing.isEmpty
      && unrevealed.isEmpty && found.isEmpty
  }

  /// The reveals that have a row.
  var shownRevealing: [Revealing] { revealing.filter(\.isShown) }

  /// Notes a reveal under way, and takes down what the banner held of an earlier one of the file.
  /// Nil while the file is still being looked for, since one wait is enough.
  func beginReveal(_ file: URL, cancel: @escaping @MainActor () -> Void) -> UInt64? {
    guard !revealing.contains(where: { $0.file == file }) else { return nil }

    let held = unrevealed.count + found.count
    unrevealed.removeAll { $0.file == file }
    found.removeAll { $0.file == file }

    lastID += 1
    revealing.append(Revealing(id: lastID, file: file, cancel: cancel))

    if unrevealed.count + found.count != held { onChange?() }

    return lastID
  }

  /// The reveal took too long to go unsaid.
  func showReveal(_ id: UInt64, drive: String?) {
    guard let index = revealing.firstIndex(where: { $0.id == id }) else { return }

    revealing[index].isShown = true
    revealing[index].drive = drive
    onChange?()
  }

  func isRevealShown(_ id: UInt64) -> Bool {
    revealing.contains { $0.id == id && $0.isShown }
  }

  func finishReveal(_ id: UInt64) {
    guard let index = revealing.firstIndex(where: { $0.id == id }) else { return }

    if revealing.remove(at: index).isShown { onChange?() }
  }

  /// Adds a download that could not be checked.
  func failReveal(_ file: URL, reason: String, retry: @escaping @MainActor () -> Void) {
    unrevealed.removeAll { $0.file == file }
    unrevealed.append(Unrevealed(file: file, reason: reason, retry: retry))
    onChange?()
  }

  /// Adds a download that waits for the user to ask for Finder.
  func offerReveal(_ file: URL, show: @escaping @MainActor () -> Void) {
    found.removeAll { $0.file == file }
    found.append(Found(file: file, show: show))
    onChange?()
  }

  /// The user's Cancel of the downloads' row. It withdraws the reveals the row names, and no open.
  func cancelReveals() {
    let cancelled = shownRevealing
    revealing.removeAll(where: \.isShown)
    onChange?()

    for item in cancelled { item.cancel() }
  }

  func retryReveals() {
    let retried = unrevealed
    unrevealed = []
    onChange?()

    for item in retried { item.retry() }
  }

  func dismissUnrevealed() {
    unrevealed = []
    onChange?()
    onDismiss?()
  }

  func showFirstFound() {
    guard !found.isEmpty else { return }

    let first = found.removeFirst()
    onChange?()
    first.show()
  }

  func dismissFound() {
    found = []
    onChange?()
    onDismiss?()
  }

  /// Adds files that wait, as one change. Each `cancel` withdraws its file's look.
  func add(_ files: [(name: String, drive: String?, cancel: @MainActor () -> Void)]) -> [UInt64] {
    let added = files.map { file in
      lastID += 1

      return Waiting(id: lastID, name: file.name, drive: file.drive, cancel: file.cancel)
    }

    waiting += added
    onChange?()

    return added.map(\.id)
  }

  /// The wait for a file has moved on to another drive.
  func name(_ id: UInt64, drive: String?) {
    guard let index = waiting.firstIndex(where: { $0.id == id }), waiting[index].drive != drive
    else { return }

    waiting[index].drive = drive
    onChange?()
  }

  /// The file answered, so it waits no more.
  func finish(_ id: UInt64) {
    guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }

    waiting.remove(at: index)
    onChange?()
  }

  /// Adds files that could not be checked, as one change.
  func fail(_ files: [Unchecked]) {
    let names = Set(files.map(\.file))

    unchecked.removeAll { names.contains($0.file) }
    unchecked += files
    onChange?()
  }

  /// Adds a file that waits for the user to ask for what comes next, its applet chooser or its
  /// question. `button` is what asks for it.
  ///
  /// A second offer of a file takes the place of the first, unless a call waits on either one.
  @discardableResult
  func offer(
    _ file: URL, button: String, choose: @escaping @MainActor () -> Void,
    withdraw: (@MainActor () -> Void)? = nil
  ) -> UInt64 {
    if withdraw == nil { ready.removeAll { $0.file == file && $0.withdraw == nil } }

    lastID += 1
    ready.append(
      Ready(id: lastID, file: file, button: button, choose: choose, withdraw: withdraw))
    onChange?()

    return lastID
  }

  /// Takes a file out of the ones ready to be asked about, as its caller stops waiting.
  func withdraw(_ id: UInt64) {
    guard let index = ready.firstIndex(where: { $0.id == id }) else { return }

    ready.remove(at: index)
    onChange?()
  }

  /// The user's Cancel, and the window's close. Every file that waits is withdrawn.
  func cancelAll() {
    let cancelled = waiting
    waiting = []
    onChange?()

    for item in cancelled { item.cancel() }
  }

  func retryAll() {
    let retried = unchecked
    unchecked = []
    onChange?()

    var groups: [RetryGroup] = []

    for item in retried where !groups.contains(where: { $0 === item.group }) {
      groups.append(item.group)
    }

    for group in groups {
      let failed = Set(retried.filter { $0.group === group }.map(\.file))

      group.run(group.order.filter(failed.contains))
    }
  }

  func dismissUnchecked() {
    unchecked = []
    onChange?()
    onDismiss?()
  }

  func chooseFirst() {
    guard !ready.isEmpty else { return }

    let first = ready.removeFirst()
    onChange?()
    first.choose()
  }

  func dismissReady() {
    let dismissed = ready
    ready = []
    onChange?()

    for item in dismissed { item.withdraw?() }

    onDismiss?()
  }

  func windowClosed() {
    let dropped = ready
    let reveals = revealing
    unchecked = []
    ready = []
    revealing = []
    unrevealed = []
    found = []
    cancelAll()

    for item in reveals { item.cancel() }

    for item in dropped { item.withdraw?() }
  }

  private static func quoted(_ name: String) -> String {
    "\u{201C}\(name)\u{201D}"
  }

  private static func named(_ file: URL) -> String {
    quoted(AddressDisplay.bounded(file.lastPathComponent))
  }

  /// What the banner says of the downloads being looked for, or nil when no row is due.
  var revealingText: String? {
    let shown = shownRevealing

    guard let first = shown.first else { return nil }

    let name = Self.named(first.file) + (first.drive.map { " on \($0)" } ?? "")

    return shown.count == 1
      ? "Still looking for the download \(name)."
      : "Still looking for \(shown.count) downloads, including \(name)."
  }

  /// What the banner says of the downloads that could not be checked, or nil when there is none.
  var unrevealedText: String? {
    guard let first = unrevealed.first else { return nil }

    let name = Self.named(first.file)

    return unrevealed.count == 1
      ? "The download \(name) could not be checked. \(first.reason)"
      : "\(unrevealed.count) downloads could not be checked, including \(name). \(first.reason)"
  }

  /// What the banner says of the downloads found late, or nil when there is none.
  var foundText: String? {
    guard let first = found.first else { return nil }

    let name = Self.named(first.file)

    return found.count == 1
      ? "The download \(name) was found."
      : "\(found.count) downloads were found, including \(name)."
  }

  /// What the banner says of the files that wait, or nil when none does.
  var waitingText: String? {
    guard let first = waiting.first else { return nil }

    let name = Self.quoted(first.name) + (first.drive.map { " on \($0)" } ?? "")

    return waiting.count == 1
      ? "Still opening \(name)." : "Still opening \(waiting.count) files, including \(name)."
  }

  /// What the banner says of the files that could not be checked, or nil when there is none.
  var uncheckedText: String? {
    guard let first = unchecked.first else { return nil }

    let name = Self.quoted(first.file.lastPathComponent)

    return unchecked.count == 1
      ? "\(name) could not be checked. \(first.reason)"
      : "\(unchecked.count) files could not be checked, including \(name). \(first.reason)"
  }

  /// The title of the button for the first file that is ready.
  var readyButton: String? { ready.first?.button }

  /// What the banner says of the files ready to be asked about, or nil when there is none.
  var readyText: String? {
    guard let first = ready.first else { return nil }

    let name = Self.quoted(first.file.lastPathComponent)

    return ready.count == 1
      ? "\(name) is ready to open."
      : "\(ready.count) files are ready to open, including \(name)."
  }
}
