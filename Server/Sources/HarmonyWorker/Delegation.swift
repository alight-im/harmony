import Foundation
import HarmonyCore
import Kten
import KwiftDB

/// Starts an independent task so the Chat Bot can take the next message.
struct Delegation: Codable, Sendable {
  let owner: String
  let reply: String
  let launch: BotLaunch

  struct Input: KtenSchemaProviding {
    var name: String
    var instructions: String

    static var ktenSchema: KtenSchema {
      .object(fields: [KtenField("name", schema: .string), KtenField("instructions", schema: .string)])
    }
  }

  static func tool(start: ReplyStart, server: SyncServer, now: @escaping @Sendable () -> Int64) -> AgentTool<Input, String> {
    AgentTool(name: "delegate_bot") { input in
      let task = BotSave(bot: UUID().uuidString.lowercased(), kind: .agent, name: input.name,
                         instructions: input.instructions, at: now())
      let launch = BotLaunch(task, command: UUID().uuidString.lowercased())
      let request = Delegation(owner: start.command.owner, reply: start.reply, launch: launch)
      return try await server.call(.delegateBot, request, answer: String.self)
    }
  }

  static func commit(_ rows: HarmonyRows, _ request: Delegation) async throws -> String {
    let launch = request.launch
    let bot = launch.definition.bot
    let key = CommandRecord.Key(owner: request.owner, command: launch.command)
    if let prior = try await rows.find(key), prior.conversation == BotRecord.conversationID(for: bot) { return bot }
    let chat = ConversationRecord.Key(owner: request.owner, conversation: BotRecord.chatConversationID)
    guard let thread = try await rows.find(chat), thread.runState == .running, thread.activeLeaf == request.reply,
          try await rows.find(BotRecord.Key(owner: request.owner, bot: BotRecord.chatID))?.enabled == true,
          try await rows.find(BotRecord.Key(owner: request.owner, bot: bot)) == nil else {
      throw FunctionFailure.refused("the Chat Bot can no longer delegate this assignment")
    }
    _ = try await BotMutations.start(launch, owner: request.owner, rows: rows)
    return bot
  }
}
