import HarmonyCore
import KwiftDB

/// Reads from this instance's own copy of the database.
///
/// A follower's copy may trail the leader's, so what is read here is only a
/// hint: every write that depends on it re-checks the rows on the leader
/// (docs/DATA.md, Worker).
enum WorkerReads {
  /// Runs `operation` against a read-only view of `database`.
  static func read<Result: Sendable>(
    _ database: Database,
    _ operation: @Sendable (HarmonyRows) async throws -> Result
  ) async throws -> Result {
    let result = try await database.runRecorded(commitWrites: false, readOnly: true) { run in
      try await operation(HarmonyRows(run))
    }
    switch result.outcome {
    case .success(let value): return value
    case .failure(let error): throw error
    }
  }
}

extension SyncServer {
  /// Calls a worker mutation on the leader and decodes its answer.
  func call<Arguments: Encodable, Answer: Decodable>(
    _ name: ServerMutationName, _ arguments: Arguments, answer: Answer.Type
  ) async throws -> Answer {
    let value = try await mutate(name.rawValue, arguments: try ValueEncoder().encode(arguments), as: WorkerIdentity.value)
    return try ValueDecoder().decode(Answer.self, from: value)
  }

  /// Calls a worker mutation on the leader that answers nothing.
  func call<Arguments: Encodable>(_ name: ServerMutationName, _ arguments: Arguments) async throws {
    _ = try await mutate(name.rawValue, arguments: try ValueEncoder().encode(arguments), as: WorkerIdentity.value)
  }
}
