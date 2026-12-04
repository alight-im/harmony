import Foundation
import HarmonyCore
@testable import HarmonyWorker
import KwiftDB
import Testing

/// What the server writes about an account's subscription logins as it signs
/// requests with them (docs/DATA.md, Model logins).
@Suite("Model login rows")
struct ModelLoginRowsTests {
  static func login(_ id: String, order: Int64, provider: ModelLoginProvider = .claude) -> ModelLoginRecord {
    ModelLoginRecord(
      owner: Chat.owner, login: id, provider: provider, email: "\(id)@example.com", order: order,
      access: "access-\(id)", refresh: "refresh-\(id)", expires: 2_000, created: 1_000, updated: 1_000
    )
  }

  @Test("logins come back in rotation order, one provider at a time")
  func rotationOrder() async throws {
    let harness = try await SyncHarness()
    let rows = ModelLoginRows(server: harness.server, database: harness.database)
    try await rows.save(Self.login("second", order: 2))
    try await rows.save(Self.login("first", order: 1))
    try await rows.save(Self.login("other", order: 0, provider: .openai))

    #expect(try await rows.logins(of: Chat.owner, with: .claude).map(\.login) == ["first", "second"])
    #expect(try await rows.logins(of: Chat.owner, with: .openai).map(\.login) == ["other"])
    #expect(try await rows.logins(of: "someone-else", with: .claude).isEmpty)
    await harness.close()
  }

  @Test func partialReportsPreserveUnexpiredLimits() async throws {
    let harness = try await SyncHarness()
    let rows = ModelLoginRows(server: harness.server, database: harness.database)
    try await rows.save(Self.login("me", order: 1))
    for window in [LoginUsageWindow(name: "7d-fable", used: 100, resets: 8_000),
                   LoginUsageWindow(name: "5h", used: 25, resets: 4_000)] {
      try await rows.record(ModelLoginUsage(owner: Chat.owner, login: "me", windows: [window], at: 2_000))
    }
    let login = try #require(try await rows.login("me", of: Chat.owner))
    #expect(login.isOutOfUsage(at: 3_000, model: "claude-fable-5-2"))
    #expect(!login.isOutOfUsage(at: 3_000, model: "claude-opus-5-5"))
    await harness.close()
  }

  @Test("usage sets the windows and the limit it names and keeps the rest")
  func usage() async throws {
    let harness = try await SyncHarness()
    let rows = ModelLoginRows(server: harness.server, database: harness.database)
    try await rows.save(Self.login("first", order: 1, provider: .openai))

    let window = LoginUsageWindow(name: "5h", used: 42, resets: 9_000, minutes: 300)
    try await rows.record(ModelLoginUsage(owner: Chat.owner, login: "first", windows: [window], at: 3_000))
    try await rows.record(ModelLoginUsage(owner: Chat.owner, login: "first", limited: 8_000, at: 4_000))

    let login = try #require(try await rows.login("first", of: Chat.owner))
    #expect(login.windows == [window])
    #expect(login.quotaUpdated == 3_000)
    #expect(login.limited == 8_000)
    #expect(login.access == "access-first")
    #expect(login.isOutOfUsage(at: 5_000))
    #expect(!login.isOutOfUsage(at: 8_001))
    await harness.close()
  }

  @Test("a conversation keeps one login per provider, the newest")
  func conversationLogin() async throws {
    let harness = try await SyncHarness()
    let rows = ModelLoginRows(server: harness.server, database: harness.database)
    let chat = try await Chat(harness: harness, conversation: "c1")
    try await chat.send(command: "k1", message: "m1", text: "hello")

    for (provider, login) in [(ModelLoginProvider.claude, "first"), (.openai, "other"), (.claude, "second")] {
      try await rows.record(ConversationLoginRecord(
        owner: Chat.owner, conversation: "c1", login: ConversationLogin(provider: provider, login: login)
      ))
    }

    let conversation = try #require(try await rows.conversation("c1", of: Chat.owner))
    #expect(conversation.login(for: .claude) == "second")
    #expect(conversation.login(for: .openai) == "other")
    #expect(conversation.logins?.count == 2)
    await harness.close()
  }
}
