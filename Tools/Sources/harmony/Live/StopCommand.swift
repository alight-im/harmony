import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// `harmony stop <conv>`: stops the conversation's running reply.
struct StopCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "stop", abstract: "Stop a conversation's running reply.")

  @Argument(help: "The conversation: an id, the start of one, or a title fragment.")
  var conversation: String

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    let reference = ConversationReference(text: conversation)
    let (id, outcome) = try await connection.resolve().connect { connection in
      let record = try await reference.resolve(on: connection)
      let outcome = try await connection.stop(StopReply(
        command: UUID().uuidString.lowercased(), conversation: record.conversation, at: millisecondsNow()))
      return (record.conversation, outcome)
    }
    let stopped = outcome == .requested
    try output.print(["conversation": id, "stopped": "\(stopped)"]) {
      stopped ? "asked \(id) to stop" : "\(id) has no reply running"
    }
  }
}
