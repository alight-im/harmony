import Foundation
import HarmonyCore
import HarmonyWorker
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
    root = FileManager.default.temporaryDirectory.appending(path: "harmony-worker-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root.appending(path: "server"), withIntermediateDirectories: true)
    database = try Database(directory: root.appending(path: "server"))
    try await HarmonySchema.install(into: await database.tables())
    // Tests sign in with the account id as the credentials.
    server = SyncServer(database: database, functions: try ServerFunctions.make()) { credentials in
      guard case .text(let account) = credentials, !account.isEmpty else { throw FunctionFailure.refused("sign in required") }
      return .text(account)
    }
  }

  /// A new replica signed in as `account`, with the app's functions unless
  /// `functions` says otherwise.
  func replica(_ account: String, functions: Functions? = nil) async throws -> Replica {
    let directory = root.appending(path: "replica-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let replica = try Replica(directory: directory, functions: try functions ?? HarmonyFunctions.make())
    let hello = try await replica.connect(credentials: .text(account))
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

  /// The row with this key as the server's database holds it.
  func find<Key: HarmonyKey>(_ key: Key) async throws -> Key.Record? {
    try await server.change { run in try await HarmonyRows(run).find(key) }
  }

  func close() {
    do {
      try FileManager.default.removeItem(at: root)
    } catch {
      Issue.record("could not remove \(root.path): \(error)")
    }
  }
}
