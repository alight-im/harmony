import Foundation
import Kten
import KwiftDB

extension BrowserEntry {
  /// Reads a stored entry, binding the record to its actual primary key.
  public init(row: AppDataRecord) throws {
    let entry = try KtenDecoder().decode(Self.self, from: row.value)
    switch row.app {
    case Self.live where entry.id == row.dataKey: break
    case Self.archive:
      guard case .tab(let tab) = entry, row.dataKey == Self.archiveKey(for: tab, at: row.updated)
      else { throw FunctionFailure.refused("archive key mismatch") }
    default: throw FunctionFailure.refused("browser entry key mismatch")
    }
    self = entry
  }

  /// Encodes the entry into the account's live browser namespace.
  public func save(at now: Int64) throws -> AppDataSave {
    AppDataSave(app: Self.live, key: id, value: try KtenEncoder().encode(self), at: now)
  }
}

/// A conditional mutation of the browser library. A move changes both namespaces atomically.
public enum BrowserChange: Codable, Sendable {
  /// Writes a record only if the previous revision is still current. Nil creates.
  case put(value: Data, previous: Data?, at: Int64)
  /// Archives a live tab. Automatic requests also recheck the user's current policy.
  case archive(id: String, previous: Data, automatic: Bool, at: Int64)
  /// Returns a tab to the live set and starts a fresh inactivity interval.
  case restore(key: String, at: Int64)
}

/// A page of the archive following a stable reverse chronological cursor.
public struct ArchiveCursor: Codable, Sendable {
  /// Last key from the preceding page.
  public var after: String?
  /// Requests the newest page when no cursor is supplied.
  public init(after: String? = nil) { self.after = after }
}

/// Every archive read and write uses the same account-prefixed primary key on client and server.
enum BrowserFunctions {
  static let page = QueryFunction(name: HarmonyQueryName.browserArchive.rawValue) { run, caller, arguments in
    let cursor = try Check.arguments(ArchiveCursor.self, from: arguments)
    return try Check.answer(try await HarmonyRows(run).archivePage(owner: caller.owner, after: cursor.after))
  }

  static let change = MutationFunction(name: HarmonyMutationName.browserChange.rawValue) { run, caller, arguments in
    let change = try Check.arguments(BrowserChange.self, from: arguments)
    let rows = HarmonyRows(run)
    let owner = try caller.owner
    func live(_ key: String) -> AppDataRecord.Key {
      AppDataRecord.Key(owner: owner, app: BrowserEntry.live, key: key)
    }
    switch change {
    case .put(let value, let previous, let at):
      guard value.count <= AppDataRecord.maximumValueBytes else { throw FunctionFailure.refused("browser record too large") }
      let entry = try KtenDecoder().decode(BrowserEntry.self, from: value)
      try Check.id(entry.id, "browser record")
      let old = try await rows.find(live(entry.id))
      if old?.value == value { return .bool(true) }
      guard old?.value == previous else { throw FunctionFailure.refused("browser record changed on another device") }
      if case .tab(let tab) = entry {
        guard BrowserAddress.permits(tab.url) else { throw FunctionFailure.refused("invalid browser address") }
      }
      try await rows.save(AppDataRecord(owner: owner, app: BrowserEntry.live, key: entry.id, value: value, updated: at))
    case .archive(let id, let previous, let automatic, let at):
      let key = live("tab:" + id)
      guard let row = try await rows.find(key), row.value == previous,
        case .tab(let tab) = try BrowserEntry(row: row) else { return .bool(false) }
      if automatic {
        var policy = BrowserEntry.Retention.halfDay
        if let setting = try await rows.find(live("retention")), case .retention(let value) = try BrowserEntry(row: setting) {
          policy = value
        }
        guard let expiry = tab.expires(policy), expiry <= at else { return .bool(false) }
      }
      if !BrowserAddress.internalPage(tab.url) {
        try await rows.save(AppDataRecord(owner: owner, app: BrowserEntry.archive,
          key: BrowserEntry.archiveKey(for: tab, at: at), value: row.value, updated: at))
      }
      try await rows.remove(key)
    case .restore(let key, let at):
      let source = AppDataRecord.Key(owner: owner, app: BrowserEntry.archive, key: key)
      guard let row = try await rows.find(source), case .tab(var tab) = try BrowserEntry(row: row),
        try await rows.find(live("tab:" + tab.id)) == nil else { return .bool(false) }
      tab.active = at
      let record = try BrowserEntry.tab(tab).save(at: at)
      try await rows.save(AppDataRecord(owner: owner, app: record.app, key: record.key, value: record.value, updated: at))
      try await rows.remove(source)
    }
    return .bool(true)
  }
}
