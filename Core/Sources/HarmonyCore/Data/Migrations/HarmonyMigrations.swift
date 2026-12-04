import Foundation
import KwiftDB

/// Every migration of Harmony's database, in id order (docs/DATA.md,
/// Database migrations).
///
/// To add one: write a ``DatabaseMigration`` in this folder, give it the next
/// id, and append it to ``all``. Never renumber, reorder or remove an entry;
/// a migration that turns out wrong is corrected by a new one.
public enum HarmonyMigrations {
  /// The migrations, by ascending id.
  public static let all: [any DatabaseMigration] = [
    KeyspaceNumberEncodingMigration(),
    PreferencesModelNamesMigration(),
    PagesTypedBlocksMigration(),
    // Memory changes record the page and the conversation behind them, and
    // prompt pins how many changes their memory includes (docs/DATA.md,
    // Memory in prompts).
    TableColumnsMigration(id: 4, name: "memory-change-origins", tables: [.memoryHistory, .promptCaches]),
    // Work memory: the work profile beside the profile, and work pages
    // (docs/DATA.md, Work memory).
    TableColumnsMigration(id: 5, name: "work-memory", tables: [.memoryDocuments, .memoryPages]),
    // Every conversation's computer and folder, and how a chat became Work
    // (docs/DATA.md, Where a conversation works).
    ConversationWorkPlacesMigration(),
    // Code review sessions name their review (docs/REVIEW.md, Review
    // sessions).
    TableColumnsMigration(id: 7, name: "code-review-sessions", tables: [.conversations]),
    // Alight became Paper, native in the app: no account keeps its App
    // (docs/PAPER.md).
    RemoveAlightAppMigration(),
    // The account's own picture (docs/DATA.md, Library and settings).
    TableColumnsMigration(id: 9, name: "preferences-avatar", tables: [.preferences]),
    // Projects pinned to the top of the list (docs/DATA.md, Projects).
    TableColumnsMigration(id: 10, name: "project-pins", tables: [.projects]),
    // Apps name their publisher; the name is the publisher's own
    // (docs/DATA.md, Publishers).
    HarmonyPublisherMigration(),
    // Sub-agents show only inside their parent's Tasks, not in the lists
    // (docs/DATA.md, Sub-agents).
    UnlistedSubagentsMigration(),
    // An App with groups keeps only its ungrouped functions in its details;
    // every function is in app_functions, read a page at a time
    // (docs/DATA.md, App functions).
    AppFunctionGroupsMigration(),
    // Events waiting for a reply's next step: steering, sub-agent reports,
    // monitor output and endings (docs/DATA.md, Conversation events).
    TableColumnsMigration(id: 14, name: "conversation-events", tables: [.conversations]),
    TableColumnsMigration(id: 15, name: "tunnel-host-tools", tables: [.tunnelDevices]),
    // Monitor progress batches are retried without reporting lines twice.
    TableColumnsMigration(id: 16, name: "monitor-progress-sequence", tables: [.tunnelCalls]),
    // Feedback reports may contain more than one screenshot.
    TableColumnsMigration(id: 17, name: "feedback-screenshots", tables: [.feedbackReports]),
    // Account-wide automatic Work folder sync.
    TableColumnsMigration(id: 18, name: "workspace-sync-preference", tables: [.preferences]),
    // Hook reviews remember who asked (docs/HOOKS.md, Data); the new index
    // finds the running review of one change without reading the rest.
    TableColumnsMigration(id: 19, name: "hook-requests", tables: [.codeReviews]),
    // Idle conversations archive their messages out of KwiftDB into immutable
    // cold blobs (ACS Storage Vault / FileStore) and hydrate on interactive writes.
    TableColumnsMigration(id: 20, name: "conversation-cold-blob", tables: [.conversations]),
    TableColumnsMigration(id: 21, name: "account-navigation-layout", tables: [.preferences]),
    // Cloud is a computer: tunnel devices are marked Cloud, logins name the
    // one computer that holds them, and sign-ins the computer they are for
    // (docs/DATA.md, Where a conversation works; Model logins).
    TableColumnsMigration(id: 22, name: "cloud-computers", tables: [.tunnelDevices, .modelLogins, .modelLoginRequests, .accountIdentities]),
    // App versions are found by their package's hash, so a package no row
    // names is deleted (plugin architecture, Serving packages).
    TableColumnsMigration(id: 23, name: "app-version-hashes", tables: [.appVersions]),
  ]

  /// The directory inside a data directory that holds migration checkpoints.
  public static let checkpointsName = "migration-checkpoints"

  /// The migrator for the database in `dataDirectory`, keeping its
  /// checkpoints in `migration-checkpoints` inside it, on the same file
  /// system, so checkpoints link tables instead of copying them.
  public static func migrator(dataDirectory: URL) throws -> DatabaseMigrator {
    try DatabaseMigrator(
      directory: dataDirectory,
      checkpoints: dataDirectory.appending(path: checkpointsName, directoryHint: .isDirectory),
      migrations: all)
  }

  /// Surveys what migration 1 would do to the database in `directory`,
  /// which no one may have open, without writing to it: meant for a
  /// checkpoint copy (``DatabaseMigrator/checkpoint(into:)``) taken while
  /// the server was briefly stopped, so the server can serve again while the
  /// survey runs.
  ///
  /// - Returns: The survey, or nil when the database's ledger already
  ///   records migration 1.
  public static func surveyKeyspaceEncoding(
    directory: URL, log: @Sendable (String) -> Void
  ) async throws -> KeyspaceEncodingSurvey? {
    let status = try await migrator(dataDirectory: directory).status()
    guard !status.applied.contains(where: { $0.id == KeyspaceNumberEncodingMigration().id }) else { return nil }
    let database = try Database(directory: directory)
    do {
      let survey = try await KeyspaceNumberEncodingMigration.survey(database, log: log)
      try await database.close()
      return survey
    } catch {
      do { try await database.close() } catch let closeError {
        log("closing \(directory.path) after the failed survey failed too: \(closeError)")
      }
      throw error
    }
  }
}
