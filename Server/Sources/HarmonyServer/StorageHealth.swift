import Foundation
import KwiftDB
import Logging

/// Watches the database's storage while harmonyd runs (docs/OBSERVABILITY.md,
/// Storage and maintenance).
///
/// Damage KwiftDB found and works around, and upkeep that failed and will be
/// retried, are logged as errors the moment they happen. A scrub reads every
/// table once per ``scrubPass`` at a steady pace, so damage is found and
/// reported before a request trips on it.
struct StorageHealth: Sendable {
  let database: Database
  let logger = Logger(label: "harmony.storage")
  /// How long one scrub pass over every table takes.
  var scrubPass = Duration.seconds(24 * 60 * 60)

  /// Runs until cancelled.
  func run() async throws {
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask { await report() }
      group.addTask { try await scrub() }
      try await group.waitForAll()
    }
  }

  /// Logs each storage event.
  private func report() async {
    for await event in await database.storageEvents() {
      switch event {
      case .damage(let damage):
        logger.error("storage.damage_found", metadata: [
          "table": "\(damage.table)", "level": "\(damage.level)", "kind": "\(damage.kind.rawValue)",
          "error": "\(damage.reason)",
          "repair": "\(damage.kind == .filter ? "none needed: compaction rewrites the table" : "harmony-database-repair salvage <data directory> \(damage.table) on the stopped server")",
        ])
      case .maintenanceFailed(let operation, let error, let retry):
        logger.error("storage.maintenance_failed", metadata: [
          "operation": "\(operation)", "error": "\(error)", "retry_after_s": "\(retry)",
        ])
      }
    }
  }

  /// Reads one table at a time, pacing a full pass across ``scrubPass``.
  private func scrub() async throws {
    let clock = ContinuousClock()
    var passStart = clock.now
    var damagedThisPass = 0
    while true {
      let step: ScrubStep
      do {
        step = try await database.scrubNext()
      } catch {
        logger.error("storage.verify_failed", metadata: ["error": "\(error)"])
        try await Task.sleep(for: .seconds(600))
        continue
      }
      if step.damage != nil { damagedThisPass += 1 }
      if step.passFinished {
        logger.info("storage.scrub.finished", metadata: [
          "tables": "\(step.tables)", "damaged": "\(damagedThisPass)",
          "took_ms": "\((clock.now - passStart).components.seconds * 1000)",
        ])
        passStart = clock.now
        damagedThisPass = 0
      }
      try await Task.sleep(for: scrubPass / max(step.tables, 1))
    }
  }
}
