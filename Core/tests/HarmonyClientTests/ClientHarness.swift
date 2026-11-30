import Foundation
import HarmonyClient
import HarmonyCore
import KwiftDB
import Testing

/// A server, a replica and a connection between them, all in process.
struct ClientHarness: Sendable {
  static let account = "ada"
  static let at: Int64 = 1_763_000_000_000

  let root: URL
  let server: SyncServer
  let transport: InProcessTransport
  let connection: HarmonyConnection
  let tokens: TokenLog

  /// Counts the tokens the connection asked for and hands out `token(attempt)`.
  actor TokenLog {
    private(set) var requests = 0
    func next() -> Int {
      requests += 1
      return requests
    }
  }

  init(
    token: @escaping @Sendable (Int) throws -> String = { _ in ClientHarness.account },
    backoff: BackoffPolicy = BackoffPolicy(),
    clock: any Clock<Duration> = ContinuousClock()
  ) async throws {
    root = FileManager.default.temporaryDirectory.appending(path: "harmony-client-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root.appending(path: "server"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: root.appending(path: "replica"), withIntermediateDirectories: true)
    let database = try Database(directory: root.appending(path: "server"))
    try await HarmonySchema.install(into: await database.tables())
    server = SyncServer(database: database, functions: try HarmonyFunctions.make()) { credentials in
      guard case .text(let account) = credentials, !account.isEmpty else { throw FunctionFailure.refused("sign in required") }
      return .text(account)
    }
    let replica = try await Replica.harmony(in: root.appending(path: "replica"))
    transport = InProcessTransport(server: server, replica: replica)
    let tokens = TokenLog()
    self.tokens = tokens
    connection = HarmonyConnection(
      replica: replica, tracking: try ConversationTracking(directory: root.appending(path: "replica")), transport: transport,
      credentials: { try token(await tokens.next()) },
      backoff: backoff, clock: clock, jitter: { 1 }
    )
  }

  /// The same server and replica directory with a fresh replica, transport
  /// and connection, as when the app quits and opens again.
  func relaunched() async throws -> ClientHarness {
    try await ClientHarness(root: root, server: server)
  }

  private init(root: URL, server: SyncServer) async throws {
    self.root = root
    self.server = server
    let replica = try await Replica.harmony(in: root.appending(path: "replica"))
    transport = InProcessTransport(server: server, replica: replica)
    let tokens = TokenLog()
    self.tokens = tokens
    connection = HarmonyConnection(
      replica: replica, tracking: try ConversationTracking(directory: root.appending(path: "replica")), transport: transport,
      credentials: { _ = await tokens.next(); return ClientHarness.account },
      backoff: BackoffPolicy(), clock: ContinuousClock(), jitter: { 1 }
    )
  }

  func cleanUp() {
    do {
      try FileManager.default.removeItem(at: root)
    } catch {
      Issue.record("could not remove \(root.path): \(error)")
    }
  }

  /// Runs the connection, and each of `work`, while `body` runs; then cancels them.
  func running<T>(alongside work: [@Sendable () async -> Void] = [], _ body: () async throws -> T) async rethrows -> T {
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask { await connection.run() }
      group.addTask { for await id in server.outboxSignals { await transport.pull(id) } }
      for run in work { group.addTask { await run() } }
      defer { group.cancelAll() }
      return try await body()
    }
  }

  /// A project `p1` through the connection.
  func createProject() async throws {
    try await connection.saveProject(ProjectSave(project: "p1", title: "Personal", at: Self.at))
  }

  /// What the worker does when a reply ends: the assistant message written
  /// as `sent`, and the conversation idle and unread.
  func finishReply(message: String, parent: String, text: String, conversation: String = "c1", at: Int64) async throws {
    try await server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(
        MessageRecord(owner: Self.account, conversation: conversation, message: message, parent: parent, role: .assistant,
                      text: text, state: .sent, created: at, updated: at))
      guard var record = try await rows.find(ConversationRecord.Key(owner: Self.account, conversation: conversation)) else { return }
      record.runState = .idle
      record.unread = true
      record.updated = at
      try await rows.save(record)
    }
  }
}

/// The first value of `sequence` that satisfies `predicate`, or a failure after `seconds`.
func firstValue<S: AsyncSequence & Sendable>(
  of sequence: S, seconds: Int = 10, where predicate: @escaping @Sendable (S.Element) -> Bool
) async throws -> S.Element where S.Element: Sendable {
  try await withThrowingTaskGroup(of: S.Element?.self) { group in
    group.addTask {
      for try await value in sequence where predicate(value) { return value }
      return nil
    }
    group.addTask {
      try await Task.sleep(for: .seconds(seconds))
      return nil
    }
    defer { group.cancelAll() }
    guard let result = try await group.next(), let value = result else { throw TimedOut() }
    return value
  }
}

/// A wait that ran out; `line` is the waiting call's.
struct TimedOut: Error {
  var line: Int = 0
}

/// Polls `condition` until it holds, or throws after `seconds`.
@MainActor
func until(seconds: Int = 10, line: Int = #line, _ condition: () -> Bool) async throws {
  let deadline = ContinuousClock.now + .seconds(seconds)
  while !condition() {
    guard ContinuousClock.now < deadline else { throw TimedOut(line: line) }
    try await Task.sleep(for: .milliseconds(10))
  }
}
