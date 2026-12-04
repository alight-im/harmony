import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyHSR

/// Runs private Bot calls against this Work thread’s verified account.
struct BotOperations {
  let connection: HarmonyConnection

  func perform(_ payload: Data, from conversation: String) async throws -> Data {
    guard let owner = try await connection.account().first(where: { $0.isSynced })?.value.owner,
          let calling = try await connection.conversation(conversation).first(where: { $0.isSynced })?.value,
          calling.owner == owner, calling.kind == .work, calling.botID == nil else {
      throw HSRCapabilityError.appDataUnavailable
    }
    try Task.checkCancellation()
    let action = try JSONDecoder().decode(HSRBotAction.self, from: payload)
    let encoder = JSONEncoder()
    let minter = Minter.system
    switch action {
    case let .list(filter, cursor):
      guard let view = BotTaskFilter(rawValue: filter.rawValue),
            let page = try await connection.botTasks(after: cursor, filter: view).first(where: { $0.isSynced })?.value
      else { throw HarmonyError.unexpectedAnswer }
      return try encoder.encode(HSRBotPage(items: page.items.map { status($0, full: false) }, next: page.next))
    case let .history(id, cursor):
      guard let page = try await connection.botHistory(id, after: cursor).first(where: { $0.isSynced })?.value else {
        throw HarmonyError.unexpectedAnswer
      }
      let items = page.items.map { post in
        HSRBotPost(id: post.id, role: post.role.rawValue, state: post.state.rawValue, text: post.text,
          replyingTo: post.replyingTo, attachments: post.attachments, created: post.created, continues: post.continues)
      }
      return try encoder.encode(HSRBotHistory(items: items, next: page.next))
    case .read(let id):
      guard let row = try await connection.botStatus(id).first(where: { $0.isSynced }) else {
        throw HarmonyError.unexpectedAnswer
      }
      return try encoder.encode(row.value.map { status($0, full: true) })
    case let .start(name, instructions, schedule):
      let save = BotSave(bot: minter.id(), kind: .agent, name: name, instructions: instructions, at: minter.now())
      return try await encoder.encode(connection.startBot(save, schedule: schedule.map(timer)).bot)
    case let .edit(id, name, instructions, enabled):
      try await connection.editBot(BotEdit(id, name: name, instructions: instructions, enabled: enabled, at: minter.now()))
      return try encoder.encode(true)
    case let .schedule(id, schedule):
      try await connection.scheduleBot(id, on: schedule.map(timer), at: minter.now())
      return try encoder.encode(true)
    case let .message(id, text, replyingTo):
      return try await encoder.encode(connection.messageBot(id, text: text, replyingTo: replyingTo))
    case let .stop(id):
      return try await encoder.encode(connection.stopBot(id))
    }
  }

  private func timer(_ schedule: HSRBotSchedule) -> TimerSchedule {
    switch schedule {
    case let .once(at): .once(at: at)
    case let .interval(minutes, start): .every(minutes, from: start)
    case let .daily(hour, minute, zone): .daily(hour: hour, minute: minute, timeZone: zone)
    case let .weekly(days, hour, minute, zone): .weekly(days, hour: hour, minute: minute, timeZone: zone)
    }
  }

  private func status(_ task: BotTask, full: Bool) -> HSRBotStatus {
    var schedule: HSRBotSchedule?
    if let timer = task.schedule {
      switch timer.kind {
      case .once:
        if let at = timer.at { schedule = .once(at: at) }
      case .interval:
        if let every = timer.every, let start = timer.start { schedule = .interval(minutes: every, start: start) }
      case .daily:
        if let hour = timer.hour, let minute = timer.minute {
          schedule = .daily(hour: hour, minute: minute, timeZone: timer.timeZone)
        }
      case .weekly:
        if let days = timer.weekdays, let hour = timer.hour, let minute = timer.minute {
          schedule = .weekly(days: days, hour: hour, minute: minute, timeZone: timer.timeZone)
        }
      }
    }
    return HSRBotStatus(id: task.bot.bot, name: task.bot.name, enabled: task.bot.enabled,
      state: (task.conversation?.runState ?? .idle).rawValue, preview: task.preview,
      failure: task.conversation?.failure, schedule: schedule, nextRun: task.nextRun,
      instructions: full ? task.bot.instructions : nil)
  }
}
