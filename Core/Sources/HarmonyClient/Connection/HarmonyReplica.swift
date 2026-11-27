import Foundation
import HarmonyCore
import KwiftDB
import Logging

extension Replica {
  /// Opens the app's replica of the Harmony database in `directory`.
  ///
  /// It runs Harmony's own functions, so sends and edits show at once, and it
  /// keeps rows the server stops holding (`ReplicaRetention.keepReleased`), so
  /// a conversation opened before still shows offline and while it syncs
  /// again; `LiveQuery.Snapshot.isSynced` says when what it shows is current.
  ///
  /// No other replica in this process may have `directory` open: this waits
  /// for one that has it to close, since two would corrupt it. Close the
  /// replica (``HarmonyConnection/close()``) when done with it.
  ///
  /// The replica is a cache of the server, so one whose storage is found
  /// corrupt when it opens is deleted and opened empty; it fills again as it
  /// syncs. Corruption found later ends ``HarmonyConnection/run()`` with
  /// ``HarmonyConnection/storageCorruption`` set; the app then discards the
  /// replica (``discardHarmony(in:)``) and opens it again. Opening reads no
  /// rows, so it takes the same time however much the replica holds.
  public static func harmony(in directory: URL) async throws -> Replica {
    let functions = try HarmonyFunctions.make()
    let replica: Replica
    do {
      replica = try await Replica.open(directory: directory, functions: functions, retention: .keepReleased)
    } catch KwiftDBError.corruptStorage(let reason) {
      harmonyLogger.error("replica storage corrupt; starting it again", metadata: ["reason": "\(reason)"])
      try discardHarmony(in: directory)
      replica = try await Replica.open(directory: directory, functions: functions, retention: .keepReleased)
    }
    // The 2026-11-26 numeric-key incident left client caches in the other
    // numeric keyspace. Drop only cached rows once; the client identity and
    // pending mutations survive and the rows sync again.
    try await replica.resetServerCacheOnce(named: "legacy-numeric-keys-2026-11-26")
    // Migration 1 (keyspace-number-encoding, 2026-11-27) moved the server to
    // the spec number encoding, so caches filled while it ran the legacy one
    // sit at keys this client no longer reads: drop them once more.
    try await replica.resetServerCacheOnce(named: "keyspace-number-encoding-2026-11-27")
    // Pages let go lately stay synced, so opening one again (a conversation
    // gone back to) shows it at once, already up to date.
    try await replica.keepLingering(
      lingeringQueries, names: [HarmonyQueryName.messages.rawValue, HarmonyQueryName.conversation.rawValue])
    return replica
  }

  /// How many queries stay subscribed after their page closes: a
  /// conversation's messages and its row, so six conversations.
  static let lingeringQueries = 12

  /// Deletes a closed replica's storage and leaves `directory` empty, ready
  /// to open again. Sends it had not delivered yet are lost with it.
  public static func discardHarmony(in directory: URL) throws {
    try FileManager.default.removeItem(at: directory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  private static let harmonyLogger = Logger(label: "harmony.replica")
}
