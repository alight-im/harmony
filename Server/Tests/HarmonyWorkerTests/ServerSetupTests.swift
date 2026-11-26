import Foundation
import HarmonyCore
import HarmonyWorker
import KwiftDB
import Testing

@Suite("Server setup")
struct ServerSetupTests {
  @Test("setup creates the tables and publishes the catalog, and running it again changes nothing", .timeLimit(.minutes(1)))
  func idempotent() async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "harmony-setup-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer {
      do {
        try FileManager.default.removeItem(at: root)
      } catch {
        Issue.record("could not remove \(root.path): \(error)")
      }
    }
    let database = try Database(directory: root)
    let server = SyncServer(database: database, functions: try ServerFunctions.make()) { _ in .text("owner") }
    let anthropic = ProviderRecord(provider: "anthropic", name: "anthropic", available: true, models: [])
    let openAI = ProviderRecord(provider: "openai", name: "openai", available: false, models: [])

    try await ServerSetup.prepare(server, providers: [anthropic, openAI])
    let version = try await database.version()
    try await ServerSetup.prepare(server, providers: [anthropic, openAI])
    #expect(try await database.version() == version)
    #expect(try await providers(in: database) == [anthropic, openAI])

    // A later publish replaces the catalog.
    try await ServerSetup.prepare(server, providers: [openAI])
    #expect(try await providers(in: database) == [openAI])
  }

  private func providers(in database: Database) async throws -> [ProviderRecord] {
    let result = try await database.runRecorded(commitWrites: false, readOnly: true) { run in
      try await HarmonyRows(run).all(ProviderRecord.self)
    }
    guard case .success(let rows) = result.outcome else { return [] }
    return rows
  }
}
