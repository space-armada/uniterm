import Darwin
import Foundation

/// A `Strict-Transport-Security` header, read as RFC 6797 section 6.1 reads it.
public struct StrictTransportSecurity: Sendable, Equatable {
  public var maxAge: Int
  public var includeSubDomains: Bool

  /// The longest max-age kept, about 68 years. A header may ask for more, and the date arithmetic
  /// stays inside the range of a `Date`.
  public static let maximumAge = Int(Int32.max)

  public init(maxAge: Int, includeSubDomains: Bool) {
    self.maxAge = maxAge
    self.includeSubDomains = includeSubDomains
  }

  /// Nil when the header is not valid, which means the browser ignores it. A valid header has
  /// exactly one `max-age` with digits for its value, which may be quoted. A directive named twice
  /// invalidates the header. A directive this version does not know, such as `preload`, is
  /// ignored. Names are case-insensitive.
  public static func parse(_ header: String) -> StrictTransportSecurity? {
    var maxAge: Int?
    var includeSubDomains = false
    var seen: Set<String> = []

    for part in header.split(separator: ";", omittingEmptySubsequences: true) {
      let directive = part.trimmingCharacters(in: .whitespaces)

      guard !directive.isEmpty else { continue }

      let pieces = directive.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
      let name = pieces[0].trimmingCharacters(in: .whitespaces).lowercased()

      guard !name.isEmpty else { return nil }

      guard seen.insert(name).inserted else { return nil }

      switch name {
      case "max-age":
        guard pieces.count == 2 else { return nil }

        var value = pieces[1].trimmingCharacters(in: .whitespaces)

        if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
          value = String(value.dropFirst().dropLast())
        }

        guard !value.isEmpty, value.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }

        maxAge = Int(value).map { min($0, maximumAge) } ?? maximumAge

      case "includesubdomains":
        includeSubDomains = true

      default:
        continue
      }
    }

    guard let maxAge else { return nil }

    return StrictTransportSecurity(maxAge: maxAge, includeSubDomains: includeSubDomains)
  }
}

/// The hosts that have asked, over HTTPS, to be reached only over HTTPS.
///
/// WebKit enforces HSTS inside its own network process and has no public way to ask whether a host
/// is covered. The browser keeps this list itself, so the address bar can tell that a host under
/// HSTS never gets the offer of plain HTTP. It is a value with no clock of its own, so a test says
/// what time it is.
///
/// A host usually has one entry. A file can hold more, and each is kept, since collapsing two
/// would lose one entry's subdomains. A host is covered when any of its entries covers it, and a
/// header replaces them all.
public struct HSTSList: Sendable, Equatable {
  public struct Entry: Sendable, Equatable {
    public var expires: Date
    public var includeSubDomains: Bool

    public init(expires: Date, includeSubDomains: Bool) {
      self.expires = expires
      self.includeSubDomains = includeSubDomains
    }
  }

  /// The most hosts kept. A page picks only its own host name, so this bounds a site that serves
  /// many names, and the soonest to expire go first.
  public static let capacity = 2_048

  /// A move of an entry's expiry smaller than this is not recorded while the entry has at least
  /// this much life left.
  static let renewalSlack: TimeInterval = 3_600

  /// Every entry, by host. No host maps to an empty array.
  public private(set) var entries: [String: [Entry]] = [:]

  public init() {}

  /// What a header does to one host: its one new entry, or nil when a `max-age` of zero removes
  /// it. Nil when the header changes nothing.
  public func change(host rawHost: String, header: String, now: Date) -> (
    host: String, entry: Entry?
  )? {
    guard let host = Self.normalized(rawHost), let policy = StrictTransportSecurity.parse(header)
    else { return nil }

    guard policy.maxAge > 0 else {
      return entries[host] == nil ? nil : (host, nil)
    }

    let expires = now.addingTimeInterval(TimeInterval(policy.maxAge))

    // A server sends the header on every response, so a live entry with a long term would move
    // by seconds each time and rewrite the file. Only a move of an hour or more, or an entry
    // with under an hour left, is worth the write.
    if let old = entries[host], old.count == 1, let only = old.first,
      only.includeSubDomains == policy.includeSubDomains,
      only.expires.timeIntervalSince(now) >= Self.renewalSlack,
      abs(expires.timeIntervalSince(only.expires)) < Self.renewalSlack
    {
      return nil
    }

    return (host, Entry(expires: expires, includeSubDomains: policy.includeSubDomains))
  }

  /// Records a header seen on a main-frame HTTPS response from `host`. An invalid header changes
  /// nothing. A `max-age` of zero removes the host. An IP literal never records, since the
  /// protocol covers names only. Returns whether the list changed.
  @discardableResult
  public mutating func record(host rawHost: String, header: String, now: Date) -> Bool {
    guard let change = change(host: rawHost, header: header, now: now) else { return false }

    let before = entries

    set(host: change.host, to: change.entry)
    prune(now: now)

    return entries != before
  }

  /// Replaces every entry for `host` with `entry`, or removes them all when it is nil. The host
  /// must be normalized.
  public mutating func set(host: String, to entry: Entry?) {
    entries[host] = entry.map { [$0] }
  }

  /// Adds one more entry for `host`, as a file holds it. The host must be normalized.
  public mutating func add(host: String, entry: Entry) {
    entries[host, default: []].append(entry)
  }

  /// True when `host`, or a parent that asked for its subdomains too, has an unexpired entry.
  public func contains(host rawHost: String, now: Date) -> Bool {
    guard let host = Self.normalized(rawHost) else { return false }

    var candidate = Substring(host)
    var exact = true

    while true {
      if let found = entries[String(candidate)],
        found.contains(where: { $0.expires > now && (exact || $0.includeSubDomains) })
      {
        return true
      }

      guard let dot = candidate.firstIndex(of: ".") else { return false }

      candidate = candidate[candidate.index(after: dot)...]
      exact = false
    }
  }

  public mutating func removeAll() {
    entries = [:]
  }

  /// Drops expired entries, then the hosts whose last entry expires soonest until the list fits.
  public mutating func prune(now: Date) {
    entries = entries.compactMapValues { found in
      let live = found.filter { $0.expires > now }

      return live.isEmpty ? nil : live
    }

    guard entries.count > Self.capacity else { return }

    let byExpiry = entries.map { (host: $0.key, last: $0.value.map(\.expires).max()!) }
      .sorted { ($0.last, $0.host) < ($1.last, $1.host) }

    for victim in byExpiry.prefix(entries.count - Self.capacity) {
      entries[victim.host] = nil
    }
  }

  /// The host in lowercase with no trailing dot, or nil for an empty name, an IP literal, or a name
  /// with a control character, a space, or a replacement character. A normalized host normalizes
  /// to itself, so every entry this build writes reads back.
  public static func normalized(_ rawHost: String) -> String? {
    var host = rawHost.lowercased()

    while host.hasSuffix(".") { host.removeLast() }

    guard !host.isEmpty,
      host.unicodeScalars.allSatisfy({ $0.value > 0x20 && $0 != "\u{7F}" && $0 != "\u{FFFD}" })
    else { return nil }

    var v4 = in_addr()
    var v6 = in6_addr()
    let bare =
      host.hasPrefix("[") && host.hasSuffix("]") ? String(host.dropFirst().dropLast()) : host

    if inet_pton(AF_INET, bare, &v4) == 1 || inet_pton(AF_INET6, bare, &v6) == 1 { return nil }

    return host
  }
}
