import Foundation
import HarmonyClient
import ArgumentParser
import HarmonyCore

/// `harmony get messages <conv>`: a conversation's messages without its header.
struct GetMessagesCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "messages", abstract: "Show a conversation's messages.")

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
    let transcript = try await connection.resolve().connect { connection in
      let record = try await reference.resolve(on: connection)
      let messages = try await connection.messages(in: record.conversation).synced()
      return ConversationTranscript(conversation: record, messages: messages, allBranches: allBranches)
    }
    let messages = last.map { Array(transcript.messages.suffix($0)) } ?? transcript.messages
    try output.print(messages) { messages.map(\.transcriptText).joined(separator: "\n\n") }
  }
}
