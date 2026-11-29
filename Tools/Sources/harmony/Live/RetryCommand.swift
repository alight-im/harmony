import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// `harmony retry <conv> [--message <id>]`: answers a user message again and
/// prints the new reply as it streams.
struct RetryCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "retry",
    abstract: "Retry a reply and print it as it streams.",
    discussion: "Without --message, retries the reply to the active branch's last user message."
  )

  @Argument(help: "The conversation: an id, the start of one, or a title fragment.")
  var conversation: String

  @Option(help: "The message to answer again: a user message, or a reply (its user message is answered again).")
  var message: String?

  @Option(help: "Retry on this model, as provider/model.")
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
      let user = try Self.userMessage(chosen, in: ConversationTranscript(conversation: record, messages: messages, allBranches: false), all: messages)
      _ = try await connection.send(SendMessage(
        command: UUID().uuidString.lowercased(), conversation: record.conversation, message: nil,
        parent: user.parent, text: "", retry: user.message, modelRoute: route, at: millisecondsNow()))
      return try await followReply(
        in: record.conversation, on: connection, before: Set(messages.map(\.message)),
        printer: ReplyPrinter(baseline: messages, json: json))
    }
    try outcome.check()
  }

  /// The user message to answer again: `chosen` (or a reply's user message),
  /// else the active branch's last user message.
  static func userMessage(_ chosen: String?, in transcript: ConversationTranscript, all: [MessageRecord]) throws -> MessageRecord {
    let conversation = transcript.conversation.conversation
    guard let chosen else {
      guard let last = transcript.messages.last(where: { $0.role == .user }) else {
        throw AccountFailure.noMessage("(a user message)", conversation: conversation)
      }
      return last
    }
    guard let message = all.first(where: { $0.message == chosen || $0.message.hasPrefix(chosen) }) else {
      throw AccountFailure.noMessage(chosen, conversation: conversation)
    }
    if message.role == .user { return message }
    guard let parent = message.parent, let user = all.first(where: { $0.message == parent }), user.role == .user else {
      throw AccountFailure.noMessage("(the user message \(chosen) answers)", conversation: conversation)
    }
    return user
  }
}
