import Foundation
import HarmonyCore
import KwiftDB
import Testing

/// A Harmony server engine and replicas wired together in process, without a
/// network: messages go straight from one to the other.
actor SyncHarness {
  let root: URL
  let database: Database
  let server: SyncServer
  private var connections: [ObjectIdentifier: UUID] = [:]

  init() async throws {
    root = FileManager.default.temporaryDirectory.appending(path: "harmony-core-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root.appending(path: "server"), withIntermediateDirectories: true)
    database = try Database(directory: root.appending(path: "server"))
    try await HarmonySchema.install(into: await database.tables())
    // Tests sign in with the account id as the credentials.
    // A hook session signs in with its grant.
    server = SyncServer(database: database, functions: try HarmonyFunctions.make()) { credentials in
      if case .document = credentials { return credentials }
      guard case .text(let account) = credentials, !account.isEmpty else { throw FunctionFailure.refused("sign in required") }
      return .text(account)
    }
  }

  /// A new replica signed in as `account`.
  func replica(_ account: String) async throws -> Replica {
    try await replica(credentials: .text(account))
  }

  /// A new replica signed in with `credentials`: an account id, or a hook
  /// session's grant.
  func replica(credentials account: Value) async throws -> Replica {
    let directory = root.appending(path: "replica-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let replica = try Replica(directory: directory, functions: try HarmonyFunctions.make())
    let hello = try await replica.connect(credentials: account)
    guard case .hello(let client, let credentials)? = hello.first,
          case .accepted(let connection, let welcome) = await server.connect(client: client, credentials: credentials)
    else { throw FunctionFailure.refused("not accepted") }
    connections[ObjectIdentifier(replica)] = connection
    _ = try await replica.receive(welcome)
    return replica
  }

  /// Delivers everything `replica` queued, and every reply, until both sides are quiet.
  @discardableResult
  func sync(_ replica: Replica) async throws -> [ReplicaEvent] {
    guard let connection = connections[ObjectIdentifier(replica)] else { return [] }
    var events: [ReplicaEvent] = []
    for message in await replica.takeOutgoing() {
      for reply in try await server.receive(message, from: connection) {
        events += try await replica.receive(reply)
      }
    }
    for reply in await server.drain(connection) { events += try await replica.receive(reply) }
    return events
  }

  /// The server's record under `key`, or nil.
  func find<Key: HarmonyKey & Sendable>(_ key: Key) async throws -> Key.Record? where Key.Record: Sendable {
    try await server.change { run in try await HarmonyRows(run).find(key) }
  }

  /// Subscribes `replica` to a query and returns its first result.
  func subscribe(_ replica: Replica, _ name: HarmonyQueryName, _ arguments: Value = .null) async throws -> (Number, Value?) {
    let query = try await replica.subscribe(name: name.rawValue, arguments: arguments)
    let events = try await sync(replica)
    return (query, Self.latest(query, in: events))
  }

  /// The last value `events` reported for `query`.
  static func latest(_ query: Number, in events: [ReplicaEvent]) -> Value? {
    var value: Value?
    for case .changed(let number, let changed) in events where number == query { value = changed }
    return value
  }

  /// The outcome `events` reported for mutation `number`.
  static func outcome(_ number: Number, in events: [ReplicaEvent]) -> SyncMutationOutcome? {
    for case .done(let done, let outcome) in events where done == number { return outcome }
    return nil
  }

  func close() {
    do {
      try FileManager.default.removeItem(at: root)
    } catch {
      Issue.record("could not remove \(root.path): \(error)")
    }
  }
}
