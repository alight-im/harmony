import Foundation
import HarmonyCore
import KwiftDB
import Kten

/// Agent transcripts for a worker on any member of the group.
///
/// Each transcript is one typed Kten binary snapshot in the
/// `agent-transcripts` collection, keyed by its session id (the assistant
/// message it ends with). No query reads the collection, so transcripts never
/// sync to apps. A save is a server-only mutation run on the replication
/// leader, since a replicated database is written only through its log. A load
/// reads this instance's own copy, which already holds every save this
/// instance made (`mutate` returns once the entry is applied locally).
public actor WorkerSessionStore: AgentSessionStore {
  static let collection = "agent-transcripts"

  private let server: SyncServer
  private let database: Database

  public init(server: SyncServer, database: Database) {
    self.server = server
    self.database = database
  }

  public func load(sessionID: String) async throws -> AgentConversation? {
    let result = try await database.runRecorded(commitWrites: false, readOnly: true) { run in
      try await run.collection(named: Self.collection).document(for: .text(sessionID))
    }
    let document: Document?
    switch result.outcome {
    case .success(let found): document = found
    case .failure(let error): throw error
    }
    guard let document else { return nil }
    guard case .bytes(let bytes) = document["kten"] else { throw AgentHarnessError.corruptSession(sessionID) }
    do {
      return try KtenDecoder().decode(AgentConversation.self, from: Data(bytes))
    } catch {
      throw AgentHarnessError.unreadableSession(sessionID, "\(error)")
    }
  }

  public func save(_ conversation: AgentConversation) async throws {
    let snapshot = SessionSnapshot(session: conversation.sessionID, kten: try KtenEncoder().encode(conversation))
    try await server.call(.sessionSave, snapshot)
  }
}

/// The leader's side of `harmony-session-save`.
enum SessionMutations {
  /// Replaces the session's snapshot. Idempotent: a repeated save writes the
  /// same document. Transcripts are documents, not table rows, so this
  /// works on the run directly.
  static let save = MutationFunction(name: ServerMutationName.sessionSave.rawValue, access: .server) { run, _, value in
    let snapshot = try ValueDecoder().decode(SessionSnapshot.self, from: value)
    try await run.collection(named: WorkerSessionStore.collection).put(
      try Document(fields: [DocumentField("kten", .bytes(Array(snapshot.kten)))]), for: .text(snapshot.session))
    return .null
  }
}
