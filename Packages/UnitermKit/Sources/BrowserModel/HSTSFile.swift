import AtomicFile
import Foundation
import KeptFile
import os

/// The HSTS list's file on disk: its format, its reader, and every read and write. All of it runs
/// off the main thread, on the store's queue, except the one bounded read at launch.
///
/// Version 2 is `{"version":2,"list":{"entries":[…]}}`, a list of entries that each name a host.
/// Each entry is read alone. One this build cannot read, such as one with a key it does not know or
/// a fault inside its own bytes, is kept as its exact bytes and written back unchanged. A member
/// this build does not know, at the top or inside `list`, is written back as read.
///
/// Version 1 keyed its entries by host inside `list.entries`, and is read entry by entry too. A
/// version 1 entry this build cannot read comes only from damage, since every version 1 writer
/// wrote the same two fields. The whole version 1 file is then copied aside before version 2 is
/// written over it.
///
/// A file that is not JSON, is past the read bound, has no version, or has a version that is not a
/// whole number above zero is moved aside, and a fresh list starts. A newer version is never
/// written over. A clear removes all of it.
struct HSTSFile: Sendable {
  enum Change: Sendable {
    /// Replaces every entry this build reads for `host`, or removes them when `entry` is nil.
    case set(host: String, entry: HSTSList.Entry?)

    /// Empties the file, kept entries and kept-aside copies included.
    case clear

    /// Reads the file again and moves it aside if it still must go. Writes nothing else.
    case reread

    /// False for a second read at launch, which has nothing to save and never makes the folder.
    var writes: Bool {
      if case .reread = self { return false }

      return true
    }
  }

  /// What a change left on disk. `list` is what this build now reads there, or nil when the file
  /// could not be used and the list in memory stays as it is. `done` is false when the change did
  /// not land.
  struct Outcome: Sendable {
    var list: HSTSList?
    var done: Bool
  }

  /// What a read found.
  enum Reading: Sendable {
    case missing
    case readable(Contents)
    case newer(Int)
    case setAside(String)
    case failed(String)
  }

  /// A file this build reads, entry by entry.
  struct Contents: Sendable {
    var list = HSTSList()

    /// The bytes of each version 2 entry this build cannot read, in the file's order.
    var kept: [[UInt8]] = []

    /// The members this build does not know, inside `list` and at the top, as key and value bytes.
    var listMembers: [(key: [UInt8], value: [UInt8])] = []
    var topMembers: [(key: [UInt8], value: [UInt8])] = []

    /// A version 1 file that held an entry this build cannot read, to copy aside before it is
    /// written over.
    var damagedVersion1: [UInt8]?
  }

  static let currentVersion = 2

  /// The most bytes a read takes. A file past it is kept aside unread. Version 2 holds at most
  /// 2,048 readable entries of under 200 bytes, so this leaves room for the entries other builds
  /// keep.
  static let maxBytes = 4 << 20

  private static let logger = Logger(subsystem: "dev.uniterm.app", category: "hsts")

  let url: URL
  let now: @Sendable () -> Date

  private var directory: URL { url.deletingLastPathComponent() }
  private var base: String { url.deletingPathExtension().lastPathComponent }
  private var lockURL: URL { directory.appending(path: "\(base).lock") }
  private var staging: URL { URL(fileURLWithPath: url.path + AtomicFile.tempMarker + "aside") }
  private var keptCopies: KeptCopies { KeptCopies(directory: directory, base: base) }

  // MARK: Reading

  /// Reads the file without the lock. A write replaces the file whole, so a read sees one version
  /// of it. Anything that moves the file takes the lock and reads it again first.
  func read() -> Reading {
    let data: Data

    do {
      data = try LockedFile.readBounded(
        url, maxBytes: Self.maxBytes, fail: { HSTSFileError(message: $0) })
    } catch CocoaError.fileReadNoSuchFile {
      return .missing
    } catch {
      return .failed(String(describing: error))
    }

    guard data.count <= Self.maxBytes else { return Self.pastBound([UInt8](data)) }

    return Self.parse([UInt8](data))
  }

  /// What to do with a file past the bound, from the start of it that was read. A newer build's
  /// file is left untouched, so its version is read first. Any other file this build would read is
  /// kept aside, since it cannot be read entry by entry within the bound. A file whose version is
  /// not near its start cannot be told from one this build would read, so it goes aside too.
  static func pastBound(_ prefix: [UInt8]) -> Reading {
    let tooLarge = Reading.setAside("it is over \(maxBytes) bytes")

    for member in PolicyFileScanner.leadingMembers(of: prefix)
    where string(prefix[member.key]) == "version" {
      guard let version = wholeNumber(prefix[member.value]), version > currentVersion else {
        return tooLarge
      }

      return .newer(version)
    }

    return tooLarge
  }

  static func parse(_ bytes: [UInt8]) -> Reading {
    let members: [PolicyFileScanner.Member]

    do {
      members = try PolicyFileScanner.members(of: bytes)
    } catch {
      return .setAside("it is not a JSON object (\(error))")
    }

    var named: [String: PolicyFileScanner.Member] = [:]
    var contents = Contents()

    for member in members {
      guard let key = string(bytes[member.key]) else { return .setAside("a key cannot be read") }

      if key == "version" || key == "list" {
        guard named.updateValue(member, forKey: key) == nil else {
          return .setAside("it names \(key) twice")
        }
      } else {
        contents.topMembers.append((Array(bytes[member.key]), Array(bytes[member.value])))
      }
    }

    guard let versionMember = named["version"] else { return .setAside("it has no version") }

    guard let version = wholeNumber(bytes[versionMember.value]) else {
      return .setAside("its version is not a whole number above 0")
    }

    guard version <= currentVersion else { return .newer(version) }

    guard let listMember = named["list"], bytes[listMember.value.lowerBound] == UInt8(ascii: "{")
    else { return .setAside("its list is missing or is not an object") }

    let listBytes = Array(bytes[listMember.value])

    // The list's bytes already scanned as one value, so a second scan of them alone succeeds.
    guard let listMembers = try? PolicyFileScanner.members(of: listBytes) else {
      return .setAside("its list cannot be read")
    }

    var entriesMember: PolicyFileScanner.Member?

    for member in listMembers {
      guard let key = string(listBytes[member.key]) else {
        return .setAside("a key in its list cannot be read")
      }

      if key == "entries" {
        guard entriesMember == nil else { return .setAside("its list names entries twice") }

        entriesMember = member
      } else {
        contents.listMembers.append(
          (Array(listBytes[member.key]), Array(listBytes[member.value])))
      }
    }

    guard let entriesMember else { return .setAside("its list has no entries") }

    let entriesBytes = Array(listBytes[entriesMember.value])

    if version == 1 {
      guard entriesBytes.first == UInt8(ascii: "{"),
        let byHost = try? PolicyFileScanner.members(of: entriesBytes)
      else { return .setAside("its version 1 entries are not an object") }

      for member in byHost {
        if let host = string(entriesBytes[member.key]),
          let entry = readEntry(Array(entriesBytes[member.value]), host: host)
        {
          contents.list.add(host: entry.host, entry: entry.entry)
        } else {
          contents.damagedVersion1 = bytes
        }
      }

      return .readable(contents)
    }

    guard entriesBytes.first == UInt8(ascii: "["),
      let ranges = try? PolicyFileScanner.elements(
        of: 0..<entriesBytes.count, in: entriesBytes, named: "the entries")
    else { return .setAside("its entries are not an array") }

    for range in ranges {
      let entryBytes = Array(entriesBytes[range])

      if let entry = readEntry(entryBytes, host: nil) {
        contents.list.add(host: entry.host, entry: entry.entry)
      } else {
        contents.kept.append(entryBytes)
      }
    }

    return .readable(contents)
  }

  /// A version as a writer spells one: digits with no sign, fraction, exponent, or leading zero,
  /// above 0. Nil when it is not. A number past `Int` is `Int.max`, which is newer than any build.
  private static func wholeNumber(_ digits: ArraySlice<UInt8>) -> Int? {
    guard let first = digits.first, (UInt8(ascii: "1")...UInt8(ascii: "9")).contains(first),
      digits.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) })
    else { return nil }

    return Int(String(decoding: digits, as: UTF8.self)) ?? Int.max
  }

  /// One entry, read strictly from its own bytes, or nil when this build cannot read it. An entry
  /// names exactly the fields this build knows, once each, with a string date, a real boolean, and
  /// a host in normal form. A version 1 entry takes its host from its key.
  static func readEntry(_ bytes: [UInt8], host keyHost: String?) -> (
    host: String, entry: HSTSList.Entry
  )? {
    guard bytes.first == UInt8(ascii: "{"),
      let members = try? PolicyFileScanner.members(of: bytes)
    else { return nil }

    var fields: [String: [UInt8]] = [:]

    for member in members {
      guard let key = string(bytes[member.key]),
        fields.updateValue(Array(bytes[member.value]), forKey: key) == nil
      else { return nil }
    }

    let known: Set<String> =
      keyHost == nil
      ? ["host", "expires", "includeSubDomains"] : ["expires", "includeSubDomains"]

    guard Set(fields.keys) == known,
      let host = keyHost ?? fields["host"].flatMap({ string($0[...]) }),
      isHost(host),
      let expiresText = fields["expires"].flatMap({ string($0[...]) }),
      let expires = try? Date(expiresText, strategy: .iso8601)
    else { return nil }

    let includeSubDomains: Bool

    switch fields["includeSubDomains"].map({ String(decoding: $0, as: UTF8.self) }) {
    case "true": includeSubDomains = true
    case "false": includeSubDomains = false
    default: return nil
    }

    return (host, HSTSList.Entry(expires: expires, includeSubDomains: includeSubDomains))
  }

  /// A host as this build writes one, in normal form. A damaged escape that leaves a control
  /// character or a replacement character fails it.
  private static func isHost(_ host: String) -> Bool {
    HSTSList.normalized(host) == host
  }

  /// The text of one JSON string token, or nil when it is not a string the strict reader takes.
  private static func string(_ token: ArraySlice<UInt8>) -> String? {
    guard token.first == UInt8(ascii: "\"") else { return nil }

    return (try? JSONSerialization.jsonObject(with: Data(token), options: .fragmentsAllowed))
      as? String
  }

  // MARK: Changes

  /// Applies changes under the lock, in order. It reads the file again first and applies only
  /// these changes to what the file holds then, so another instance's entries and its clear
  /// survive. A clear comes alone.
  func apply(_ changes: [Change]) -> Outcome {
    do {
      if changes.contains(where: \.writes) {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      }

      return try LockedFile.locked(
        at: lockURL, fail: { HSTSFileError(message: $0) },
        {
          if changes.contains(where: { if case .clear = $0 { true } else { false } }) {
            return clear()
          }

          return update(changes)
        })
    } catch {
      Self.logger.error("the HSTS list could not be saved: \(String(describing: error))")

      return Outcome(list: nil, done: false)
    }
  }

  private func update(_ changes: [Change]) -> Outcome {
    var contents: Contents

    switch read() {
    case .missing:
      contents = Contents()

    case .readable(let read):
      contents = read

    case .newer(let version):
      Self.logger.error(
        "the HSTS list has version \(version), so it stays untouched")
      return Outcome(list: nil, done: false)

    case .failed(let reason):
      Self.logger.error("the HSTS list could not be read: \(reason)")
      return Outcome(list: nil, done: false)

    case .setAside(let reason):
      guard moveAside(because: reason) else { return Outcome(list: nil, done: false) }

      contents = Contents()
    }

    contents.list.prune(now: now())

    guard changes.contains(where: \.writes) else { return Outcome(list: contents.list, done: true) }

    for case .set(let host, let entry) in changes {
      contents.list.set(host: host, to: entry)
    }

    contents.list.prune(now: now())

    if let damaged = contents.damagedVersion1, !copyAside(damaged) {
      return Outcome(list: nil, done: false)
    }

    let data = Self.encode(contents)

    // A save never writes what its own reader would refuse.
    guard data.count <= Self.maxBytes else {
      Self.logger.error("the HSTS list would pass \(Self.maxBytes) bytes, so it was not saved")
      return Outcome(list: nil, done: false)
    }

    do {
      try AtomicFile.write(data, to: url)
    } catch {
      Self.logger.error("the HSTS list could not be written: \(String(describing: error))")
      return Outcome(list: nil, done: false)
    }

    return Outcome(list: contents.list, done: true)
  }

  /// Removes every entry, every kept-aside copy, and any staging copy a crash left, then writes an
  /// empty version 2 file. An older build then finds a file it leaves alone, not a missing one it
  /// would start again at version 1. Done only when every removal and the write succeeded.
  private func clear() -> Outcome {
    var done = true
    let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
    let leftovers = names.filter { $0.hasPrefix(url.lastPathComponent + AtomicFile.tempMarker) }

    for copy in keptCopies.files + leftovers.map({ directory.appending(path: $0) }) {
      do {
        try FileManager.default.removeItem(at: copy)
      } catch {
        Self.logger.error(
          "a kept-aside HSTS copy could not be removed: \(String(describing: error))")
        done = false
      }
    }

    do {
      try AtomicFile.write(Self.encode(Contents()), to: url)
    } catch {
      Self.logger.error("the HSTS list could not be emptied: \(String(describing: error))")
      done = false
    }

    return Outcome(list: HSTSList(), done: done)
  }

  /// Moves the file aside as the newest kept copy. The caller holds the lock and has just read the
  /// file again.
  private func moveAside(because reason: String) -> Bool {
    do {
      let kept = try keptCopies.keep(url)

      // The log line is the notice, so it names the copy in the clear. The path is the user's own
      // file. Every reason is fixed text of this build's, never the file's bytes, since the log
      // outlives Clear Website Data and a damaged value can name a host.
      Self.logger.error(
        "the HSTS list was kept aside at \(kept.path, privacy: .public), since \(reason, privacy: .public), and a fresh list starts"
      )

      return true
    } catch {
      Self.logger.error(
        "the HSTS list could not be kept aside (\(String(describing: error))), so it stays")

      return false
    }
  }

  /// Copies a damaged version 1 file aside, unless a kept copy already holds the same bytes. An
  /// older build may write the same file again, and each conversion would otherwise add a copy.
  private func copyAside(_ bytes: [UInt8]) -> Bool {
    let data = Data(bytes)

    // Only a copy of the same size can hold the same bytes, so only those are read, and each read
    // is bounded like the file's own.
    for copy in keptCopies.files {
      let size = (try? FileManager.default.attributesOfItem(atPath: copy.path))?[.size] as? Int

      guard size == data.count else { continue }

      let held = try? LockedFile.readBounded(
        copy, maxBytes: Self.maxBytes, fail: { HSTSFileError(message: $0) })

      if held == data { return true }
    }

    do {
      try AtomicFile.write(data, to: staging)

      let kept = try keptCopies.keep(staging)

      Self.logger.error(
        "the HSTS list held unreadable version 1 entries, so it was copied to \(kept.path, privacy: .public)"
      )

      return true
    } catch {
      Self.logger.error(
        "a damaged HSTS list could not be copied aside (\(String(describing: error))), so it stays")

      return false
    }
  }

  // MARK: Writing

  static func encode(_ contents: Contents) -> Data {
    var entries: [[UInt8]] = []

    for host in contents.list.entries.keys.sorted() {
      for entry in contents.list.entries[host] ?? [] {
        entries.append(Array(encode(host: host, entry: entry).utf8))
      }
    }

    entries.append(contentsOf: contents.kept)

    var out = Array(#"{"version":\#(currentVersion),"list":{"entries":["#.utf8)

    for (index, entry) in entries.enumerated() {
      if index > 0 { out.append(UInt8(ascii: ",")) }

      out.append(contentsOf: entry)
    }

    out.append(UInt8(ascii: "]"))
    append(contents.listMembers, to: &out)
    out.append(UInt8(ascii: "}"))
    append(contents.topMembers, to: &out)
    out.append(UInt8(ascii: "}"))

    return Data(out)
  }

  private static func append(_ members: [(key: [UInt8], value: [UInt8])], to out: inout [UInt8]) {
    for member in members {
      out.append(UInt8(ascii: ","))
      out.append(contentsOf: member.key)
      out.append(UInt8(ascii: ":"))
      out.append(contentsOf: member.value)
    }
  }

  private static func encode(host: String, entry: HSTSList.Entry) -> String {
    let quoted =
      (try? JSONSerialization.data(
        withJSONObject: host, options: [.fragmentsAllowed, .withoutEscapingSlashes]))
      .map { String(decoding: $0, as: UTF8.self) } ?? "\"\""

    return #"{"expires":"\#(entry.expires.formatted(.iso8601))","host":\#(quoted),"#
      + #""includeSubDomains":\#(entry.includeSubDomains)}"#
  }
}

struct HSTSFileError: Error, CustomStringConvertible {
  let message: String

  var description: String { message }
}
