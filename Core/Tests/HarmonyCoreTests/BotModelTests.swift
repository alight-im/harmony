import Foundation
@testable import HarmonyCore
import KwiftDB
import Testing

/// The model a Bot answers with is chosen in its thread; everything else about
/// the thread belongs to the Bot's definition.
@Suite("Bot model")
struct BotModelTests {
  private static let at: Int64 = 1_763_000_000_000
  private static let thread = BotRecord.conversationID(for: BotRecord.chatID)
  private static let route = ModelRoute(provider: "anthropic", model: "claude-opus-5-6")

  /// The Bot's thread after `save` was sent for it.
  private static func thread(after save: ConversationSave) async throws -> ConversationRecord? {
    let harness = try await SyncHarness()
    let bot = BotRecord(
      owner: "ada", bot: BotRecord.chatID, kind: .chat, name: "Dot", instructions: "", created: 1, updated: 1)
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(AccountRecord(owner: "ada", tier: "pro", created: 1))
      try await rows.save(bot)
      try await rows.save(bot.newThread)
    }
    let replica = try await harness.replica("ada")
    _ = try await replica.mutate(
      name: HarmonyMutationName.conversationSave.rawValue, arguments: try ValueEncoder().encode(save))
    _ = try await harness.sync(replica)
    let saved = try await harness.server.change { run in
      try await HarmonyRows(run).find(ConversationRecord.Key(owner: "ada", conversation: thread))
    }
    await harness.close()
    return saved
  }

  @Test("its thread takes a model and a thinking level", .timeLimit(.minutes(1)))
  func takesAModel() async throws {
    let saved = try await Self.thread(
      after: ConversationSave(conversation: Self.thread, modelRoute: Self.route, thinking: "high", at: Self.at))
    #expect(saved?.modelRoute == Self.route.v2)
    #expect(saved?.thinking == "high")
    #expect(saved?.title == "Dot")
  }

  @Test("a change of anything else is refused whole, its model included", .timeLimit(.minutes(1)))
  func refusesTheRest() async throws {
    let saved = try await Self.thread(
      after: ConversationSave(conversation: Self.thread, title: "Renamed", modelRoute: Self.route, at: Self.at))
    #expect(saved?.title == "Dot")
    #expect(saved?.modelRoute == nil)
  }
}
