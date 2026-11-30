import HarmonyCore

/// Called inside a server write transaction. The pending row and any future
/// scheduler cursor update can commit together, without involving plugin dispatch.
enum BotWakeQueue {
  enum Outcome: Equatable {
    case enqueued, alreadyQueued, unavailable
  }

  static func enqueue(
    _ rows: HarmonyRows, owner: String, bot: String, timer: String, due: Int64, at: Int64
  ) async throws -> Outcome {
    let wake = BotWakeRecord(owner: owner, bot: bot, timer: timer, due: due, created: at)
    if try await rows.find(wake.key) != nil { return .alreadyQueued }
    guard let definition = try await rows.find(BotRecord.Key(owner: owner, bot: bot)),
      definition.kind == .agent, definition.enabled
    else { return .unavailable }
    try await rows.save(wake)
    return .enqueued
  }
}
