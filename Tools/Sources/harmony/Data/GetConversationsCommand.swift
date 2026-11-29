import Foundation
import HarmonyClient
import ArgumentParser
import HarmonyCore

/// `harmony get conversations`: the account's conversations, most recently
/// updated first.
struct GetConversationsCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "conversations",
    abstract: "List conversations, most recently updated first."
  )

  @Option(help: "Only this kind: chat, work, planning or review.")
  var kind: String?

  @Option(name: .shortAndLong, help: "At most this many.")
  var limit = 50

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func validate() throws {
    if let kind, ConversationKind(rawValue: kind) == nil {
      throw ValidationError("--kind is one of chat, work, planning, review")
    }
  }

  func run() async throws {
    let kind = kind.flatMap(ConversationKind.init(rawValue:))
    let all = try await connection.resolve().connect { try await $0.conversations().synced() }
    let conversations = all
      .filter { kind == nil || $0.kind == kind }
      .sorted { $0.updated > $1.updated }
      .prefix(limit)
    try output.print(Array(conversations)) { conversations.map(\.summaryLine).joined(separator: "\n") }
  }
}
