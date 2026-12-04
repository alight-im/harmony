import Foundation
import HarmonyCore
import Kten
import KwiftDB

/// Lets the Chat Bot take the name the person gives it in conversation: the
/// Bot is set up by talking, not by a settings form.
struct BotNaming: Codable, Sendable {
  let owner: String
  let reply: String
  let name: String
  let at: Int64

  struct Input: KtenSchemaProviding {
    var name: String

    static var ktenSchema: KtenSchema {
      .object(fields: [KtenField("name", schema: .string)])
    }
  }

  static func tool(start: ReplyStart, server: SyncServer, now: @escaping @Sendable () -> Int64) -> AgentTool<Input, String> {
    AgentTool(name: "set_bot_name") { input in
      let request = BotNaming(owner: start.command.owner, reply: start.reply, name: input.name, at: now())
      return try await server.call(.nameBot, request, answer: String.self)
    }
  }

  static func commit(_ rows: HarmonyRows, _ request: BotNaming) async throws -> String {
    let name = request.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let bot = try await rows.find(BotRecord.Key(owner: request.owner, bot: BotRecord.chatID)), bot.enabled else {
      throw FunctionFailure.refused("the Bot is paused or unavailable")
    }
    let chat = ConversationRecord.Key(owner: request.owner, conversation: BotRecord.chatConversationID)
    guard let thread = try await rows.find(chat), thread.runState == .running, thread.activeLeaf == request.reply else {
      throw FunctionFailure.refused("the Bot can only rename itself while replying")
    }
    let save = BotSave(bot: BotRecord.chatID, kind: .chat, name: name, instructions: bot.instructions,
      enabled: bot.enabled, at: request.at)
    return try await BotMutations.store(save, owner: request.owner, rows: rows).name
  }
}
