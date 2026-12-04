import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// Drives the same owner-bound definitions and turns as Harmony's Bot tab.
struct BotCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "bot",
    abstract: "Manage Harmony Bot and its private tasks.",
    subcommands: [Tasks.self, Show.self, History.self, Start.self, Edit.self, Schedule.self, Message.self, Stop.self])

  struct Tasks: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Read a page of recent Bot activity.")
    @OptionGroup var account: AccountConnectionOptions
    @OptionGroup var output: OutputOptions
    @Option(help: "all, running, or scheduled") var filter = "all"
    @Option(help: "Cursor returned by the previous page.") var after: String?

    func run() async throws {
      guard let view = BotTaskFilter(rawValue: filter) else { throw ValidationError("Unknown task filter.") }
      let cursor = after
      let page = try await account.resolve().connect { try await $0.botTasks(after: cursor, filter: view).synced() }
      try output.print(page) {
        (page.items.map(BotCommand.line) + (page.next.map { ["next \($0)"] } ?? [])).joined(separator: "\n")
      }
    }
  }

  struct Show: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show one task or the Chat Bot.")
    @OptionGroup var account: AccountConnectionOptions
    @OptionGroup var output: OutputOptions
    @Argument var id = BotRecord.chatID

    func run() async throws {
      let target = id
      let row = try await account.resolve().connect { try await $0.botStatus(target).synced() }
      guard let row else { throw ValidationError("Bot not found in this account.") }
      try output.print(row) { BotCommand.line(row) + "\n" + row.bot.instructions }
    }
  }

  struct History: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Read a Bot's private messages, newest first.")
    @OptionGroup var account: AccountConnectionOptions
    @OptionGroup var output: OutputOptions
    @Argument var id = BotRecord.chatID
    @Option(help: "Cursor returned by the previous page.") var after: String?

    func run() async throws {
      let target = id, cursor = after
      let page = try await account.resolve().connect { try await $0.botHistory(target, after: cursor).synced() }
      try output.print(page) {
        var lines = page.items.map { post in
          let reference = post.replyingTo.map { " ↩ " + $0 } ?? ""
          let files = post.attachments == 0 ? "" : " (\(post.attachments) files)"
          return "\(post.id) \(post.role.rawValue) \(post.state.rawValue)\(reference)\(files)\n\(post.text)"
        }
        if let next = page.next { lines.append("next \(next)") }
        return lines.joined(separator: "\n")
      }
    }
  }

  struct Start: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Start a private task immediately.")
    @OptionGroup var account: AccountConnectionOptions
    @OptionGroup var output: OutputOptions
    @Argument var name: String
    @Argument var instructions: String

    func run() async throws {
      let save = BotSave(bot: Minter.system.id(), kind: .agent, name: name,
        instructions: instructions, at: Minter.system.now())
      let record = try await account.resolve().connect { try await $0.startBot(save) }
      try output.print(record.bot) { record.bot }
    }
  }

  struct Edit: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Rename, change instructions, pause or enable.")
    @OptionGroup var account: AccountConnectionOptions
    @OptionGroup var output: OutputOptions
    @Argument var id: String
    @Option var name: String?
    @Option var instructions: String?
    @Option(help: "Enable future turns (true or false).") var enabled: Bool?

    func run() async throws {
      guard name != nil || instructions != nil || enabled != nil else { throw ValidationError("No edit specified.") }
      let target = id, title = name, text = instructions, on = enabled
      let record = try await account.resolve().connect { connection in
        try await connection.editBot(BotEdit(target, name: title, instructions: text, enabled: on, at: Minter.system.now()))
      }
      try output.print(record) { record.bot }
    }
  }

  struct Schedule: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Set or clear a task’s timer.")
    @OptionGroup var account: AccountConnectionOptions
    @OptionGroup var output: OutputOptions
    @Argument var id: String
    @Flag var clear = false
    @Option(help: "ISO 8601 instant for a one-time wake.") var once: String?
    @Option(help: "Repeat every N minutes.") var every: Int64?
    @Option(help: "Local wall time HH:mm.") var time: String?
    @Option(help: "IANA time zone for --time.") var zone: String?
    @Option(help: "Comma-separated weekdays for --time. Monday is 1.") var days: String?

    func run() async throws {
      let now = Minter.system.now(), target = id
      let timer = try schedule(at: now)
      try await account.resolve().connect { try await $0.scheduleBot(target, on: timer, at: now) }
      try output.print(target) { target }
    }

    private func schedule(at now: Int64) throws -> TimerSchedule? {
      guard [clear, once != nil, every != nil, time != nil].filter({ $0 }).count == 1,
            time != nil || (days == nil && zone == nil) else {
        throw ValidationError("Choose one of --clear, --once, --every or --time. --days and --zone need --time.")
      }
      if clear { return nil }
      if let once { return .once(at: Int64(try Date(once, strategy: .iso8601).timeIntervalSince1970 * 1000)) }
      if let every { return .every(every, from: now) }
      let parts = (time ?? "").split(separator: ":", omittingEmptySubsequences: false)
      guard let zone, parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else {
        throw ValidationError("Expected --time HH:mm --zone Area/City.")
      }
      if let days {
        let weekdays = try days.split(separator: ",", omittingEmptySubsequences: false).map { day in
          guard let number = Int(day) else { throw ValidationError("Expected weekdays 1 to 7.") }
          return number
        }
        return .weekly(weekdays, hour: hour, minute: minute, timeZone: zone)
      }
      return .daily(hour: hour, minute: minute, timeZone: zone)
    }
  }

  struct Message: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Send a turn, or steer one in progress.")
    @OptionGroup var account: AccountConnectionOptions
    @OptionGroup var output: OutputOptions
    @Option var to = BotRecord.chatID
    @Option(help: "Message id to quote in this conversation.") var replyTo: String?
    @Argument var text: String

    func run() async throws {
      let target = to, body = text, quote = replyTo
      let message = try await account.resolve().connect { try await $0.messageBot(target, text: body, replyingTo: quote) }
      try output.print(message) { message }
    }
  }

  struct Stop: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Stop this turn while keeping the timer.")
    @OptionGroup var account: AccountConnectionOptions
    @OptionGroup var output: OutputOptions
    @Argument var id: String

    func run() async throws {
      let target = id
      let stopped = try await account.resolve().connect { try await $0.stopBot(target) }
      try output.print(stopped) { stopped ? "requested" : "idle" }
    }
  }

  private static func line(_ task: BotTask) -> String {
    let state = task.bot.enabled ? task.conversation?.runState.rawValue ?? "idle" : "paused"
    let preview = (task.conversation?.failure ?? task.preview).split(whereSeparator: \.isNewline).joined(separator: " ")
    return [task.id, state, task.bot.name, task.nextRun?.timestampText ?? "-", preview].joined(separator: "\t")
  }
}
