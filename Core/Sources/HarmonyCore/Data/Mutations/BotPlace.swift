import Foundation
import KwiftDB

/// The computer the Chat Bot and its tasks run on (docs/DATA.md, Bots).
public enum BotPlace {
  /// Stores the person's choice on their Chat Bot.
  static let save = MutationFunction(name: HarmonyMutationName.botComputer.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(BotComputerSave.self, from: arguments)
    let rows = HarmonyRows(run)
    try await BotAccess.check(owner: owner, rows: rows)
    guard var bot = try await rows.find(BotRecord.Key(owner: owner, bot: BotRecord.chatID)) else {
      throw FunctionFailure.refused("Set up your Bot first.")
    }
    if let computer = save.computer {
      guard let device = try await rows.find(TunnelDeviceRecord.Key(owner: owner, device: computer)) else {
        throw FunctionFailure.refused("That computer is not one of yours.")
      }
      guard device.limitsBots == true || computer == bot.computer else {
        throw FunctionFailure.refused("Update Harmony on \(device.name) before your Bot can run there.")
      }
    }
    bot.computer = save.computer
    bot.updated = max(bot.updated, save.at)
    try await rows.save(bot)
    return try Check.answer(bot)
  }

  /// Moves a Bot which ran on `device`, now removed, to `replacement`, or to
  /// no computer.
  static func move(from device: String, to replacement: String?, owner: String, rows: HarmonyRows) async throws {
    guard var bot = try await rows.find(BotRecord.Key(owner: owner, bot: BotRecord.chatID)), bot.computer == device
    else { return }
    bot.computer = replacement
    try await rows.save(bot)
  }

  /// Whether `conversation` is the Bot's: its thread, a task's, or a
  /// sub-agent started under one. A chain too deep to follow, or with a
  /// parent which is gone, counts as the Bot's, so it is never given more
  /// than a Bot has.
  public static func isBots(_ conversation: String, owner: String, rows: HarmonyRows) async throws -> Bool {
    var next = conversation
    for _ in 0...TunnelCallRequester.deepestParent {
      if BotRecord.id(forConversation: next) != nil { return true }
      guard let record = try await rows.find(ConversationRecord.Key(owner: owner, conversation: next))
      else { return next != conversation }
      guard let parent = record.parent else { return false }
      next = parent
    }
    return true
  }

  /// The computer `name` means among `devices`: by its name, whatever the
  /// case, or its machine id; nil for `none`.
  public static func device(named name: String, in devices: [TunnelDevice]) throws(Unknown) -> TunnelDevice? {
    if name.lowercased() == "none" { return nil }
    let named = devices.filter { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame || $0.machine == name }
    guard named.count == 1 else { throw Unknown(name: name, matches: named, known: devices) }
    return named[0]
  }

  /// No computer, or more than one, goes by a name.
  public struct Unknown: LocalizedError, Equatable {
    public var name: String
    public var matches: [TunnelDevice]
    public var known: [TunnelDevice]

    public var errorDescription: String? {
      if matches.isEmpty {
        let names = known.map(\.name).joined(separator: ", ")
        return "You have no computer named \(name). Choose none\(names.isEmpty ? "" : " or one of: " + names)."
      }
      return "More than one computer is named \(name): use one of \(matches.map(\.machine).joined(separator: ", "))."
    }
  }
}
