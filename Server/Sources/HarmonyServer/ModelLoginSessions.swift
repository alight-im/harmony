import Foundation
import HarmonyCore
import HarmonyWorker

/// One ``ModelLoginSession`` per linked login, made on first use.
actor ModelLoginSessions {
  private let rows: ModelLoginRows
  private let now: @Sendable () -> Date
  private var sessions: [String: ModelLoginSession] = [:]

  init(rows: ModelLoginRows, now: @escaping @Sendable () -> Date = Date.init) {
    self.rows = rows
    self.now = now
  }

  /// The session of `record`'s login, brought up to date with it.
  func session(for record: ModelLoginRecord) async -> ModelLoginSession {
    if let session = sessions[record.login] {
      await session.adopt(record)
      return session
    }
    let session = ModelLoginSession(record: record, rows: rows, now: now)
    sessions[record.login] = session
    return session
  }
}
