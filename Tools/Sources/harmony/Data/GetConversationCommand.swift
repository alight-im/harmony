import Foundation
import HarmonyClient
import ArgumentParser
import HarmonyCore

/// `harmony get conversation <conv>`: one conversation with its messages,
/// their parts, tool calls (input, output, error) and failures.
struct GetConversationCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "conversation",
    abstract: "Show a conversation: messages, tool calls with input and output, failures."
  )

  @Argument(help: "The conversation: an id, the start of one, or a title fragment.")
  var conversation: String

  @Flag(help: "Every branch's messages, not only the active one.")
  var allBranches = false

  @Option(name: .shortAndLong, help: "Only the newest this many messages.")
  var last: Int?

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    let reference = ConversationReference(text: conversation)
    let allBranches = allBranches
    var transcript = try await connection.resolve().connect { connection in
      let record = try await reference.resolve(on: connection)
      let messages = try await connection.messages(in: record.conversation).synced()
      return ConversationTranscript(conversation: record, messages: messages, allBranches: allBranches)
    }
    if let last { transcript.messages = Array(transcript.messages.suffix(last)) }
    try output.print(transcript) { transcript.text }
  }
}
