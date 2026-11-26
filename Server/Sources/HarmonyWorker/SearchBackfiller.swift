import HarmonyCore
import KwiftDB
import Logging

/// Indexes the messages written before the search index existed, one
/// account at a time, a few conversations per step, until every account is
/// done (docs/DATA.md, Search). New messages are indexed as they are saved.
public struct SearchBackfiller: Sendable {
  /// The pause between steps, so replies and sync stay ahead of upkeep.
  public static let pause: Duration = .milliseconds(200)

  private static let logger = Logger(label: "harmony.search-backfill")

  private let server: SyncServer
  private let database: Database

  public init(server: SyncServer, database: Database) {
    self.server = server
    self.database = database
  }

  /// Runs until every account is indexed or the task is cancelled.
  public func run() async {
    do {
      let owners = try await WorkerReads.read(database) { rows in
        let accounts = try await rows.all(AccountRecord.self).map(\.owner)
        let done = Set(try await rows.all(SearchBackfillRecord.self).filter(\.done).map(\.owner))
        return accounts.filter { !done.contains($0) }
      }
      for owner in owners {
        let started = ContinuousClock.now
        while try await !server.call(.searchBackfill, SearchBackfillStep(owner: owner), answer: Bool.self) {
          try await Task.sleep(for: Self.pause)
        }
        Self.logger.info("search index built", metadata: [
          "owner": "\(owner)", "took": "\(ContinuousClock.now - started)",
        ])
      }
    } catch is CancellationError {
      // The server is stopping; the next start carries on where this left off.
      return
    } catch {
      Self.logger.error("search backfill stopped", metadata: ["error": "\(error)"])
    }
  }
}
