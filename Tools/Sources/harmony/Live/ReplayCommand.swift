import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// `harmony replay <conv> --message <id>`: sends the same input again in a
/// new conversation of the same kind, model and place, to reproduce a failure.
struct ReplayCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "replay",
    abstract: "Re-send a message's input to a new conversation, to reproduce a failure.",
    discussion: """
      The new conversation has the same kind, Work folder, computer, model and reasoning effort; only \
      the one message is sent, not the conversation before it.
      """
  )

  @Argument(help: "The conversation: an id, the start of one, or a title fragment.")
  var conversation: String

  @Option(help: "The message to replay: a user message, or a reply (its user message is replayed).")
  var message: String

  @Option(help: "Replay on this model instead, as provider/model.")
  var model: String?

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    let reference = ConversationReference(text: conversation)
    let chosen = message
    let route = try model.map { try ModelChoice($0).route }
    let json = output.json
    let outcome = try await connection.resolve().connect(timeout: nil) { connection in
      let record = try await reference.resolve(on: connection)
      let messages = try await connection.messages(in: record.conversation).synced()
      let user = try RetryCommand.userMessage(
        chosen, in: ConversationTranscript(conversation: record, messages: messages, allBranches: true), all: messages)
      let replay = UUID().uuidString.lowercased()
      if !json { print("conversation \(replay)") }
      _ = try await connection.send(SendMessage(
        command: UUID().uuidString.lowercased(), conversation: replay,
        newConversation: NewConversation(
          title: "Replay of \(record.displayTitle)", kind: record.kind, folder: record.folder, device: record.device,
          bashMode: record.bashMode),
        message: UUID().uuidString.lowercased(), parent: nil, text: user.text, attachments: user.attachments,
        modelRoute: route ?? user.model ?? record.modelRoute, thinking: record.thinking, at: millisecondsNow()))
      return try await followReply(in: replay, on: connection, before: [], printer: ReplyPrinter(baseline: [], json: json))
    }
    try outcome.check()
  }
}
