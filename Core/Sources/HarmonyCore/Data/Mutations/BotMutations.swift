import Foundation
import KwiftDB

/// `harmony-bot-save` (docs/DATA.md, Mutations; docs/BOTS.md, Definitions).
enum BotMutations {
  /// Creates or changes one of the caller's bots.
  ///
  /// The owner is the caller's identity, never an argument. A person has one
  /// Chat Bot, stored under the fixed id `BotRecord.chatID`; no other id may
  /// hold a Chat Bot and no Agent Bot may take that id. A saved bot keeps its
  /// kind and its creation time.
  static let save = MutationFunction(name: HarmonyMutationName.botSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(BotSave.self, from: arguments)
    try Check.id(save.bot, "bot")
    guard !save.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw FunctionFailure.refused("a bot needs a name")
    }
    guard save.instructions.count <= Check.maximumText else {
      throw FunctionFailure.refused("the instructions are too long")
    }
    switch save.kind {
    case .chat:
      guard save.bot == BotRecord.chatID else {
        throw FunctionFailure.refused("a person has one Chat Bot, with the id \(BotRecord.chatID)")
      }
    case .agent:
      guard save.bot != BotRecord.chatID else {
        throw FunctionFailure.refused("the id \(BotRecord.chatID) belongs to the Chat Bot")
      }
    }
    let rows = HarmonyRows(run)
    let existing = try await rows.find(BotRecord.Key(owner: owner, bot: save.bot))
    if let existing, existing.kind != save.kind {
      throw FunctionFailure.refused("a bot's kind cannot change")
    }
    let record = BotRecord(
      owner: owner, bot: save.bot, kind: save.kind, name: save.name, instructions: save.instructions,
      enabled: save.enabled ?? existing?.enabled ?? true,
      created: existing?.created ?? save.at,
      updated: max(existing?.updated ?? save.at, save.at))
    try await rows.save(record)
    return try Check.answer(record)
  }
}
