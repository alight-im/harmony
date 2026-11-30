import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore

/// `harmony steer <conv> "text" [--next-step]`: sends a message into a
/// conversation's running reply, as the apps' composer does while a reply
/// runs (docs/DATA.md, Steering; docs/CLI.md, Live debugging).
struct SteerCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "steer",
    abstract: "Send a message into a conversation's running reply.",
    discussion: """
      By default it goes in at once: the script or wait the reply is on becomes a background job and \
      the model reads the message now. --next-step holds it for the reply's next step instead.
      """
  )

  @Argument(help: "The conversation: an id, the start of one, or a title fragment.")
  var conversation: String

  @Argument(help: "The message.")
  var text: String

  @Flag(help: "Wait for the reply's next step instead of interrupting the tool it waits on.")
  var nextStep = false

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    let reference = ConversationReference(text: conversation)
    let text = text
    let interrupts = !nextStep
    let (id, steered) = try await connection.resolve().connect { connection in
      let record = try await reference.resolve(on: connection)
      let steered = try await connection.steer(SteerMessage(
        conversation: record.conversation, text: text, at: millisecondsNow(),
        message: UUID().uuidString.lowercased(), interrupts: interrupts))
      return (record.conversation, steered)
    }
    try output.print(["conversation": id, "steered": "\(steered)"]) {
      steered
        ? "sent into \(id)'s running reply" + (interrupts ? "" : " for its next step")
        : "\(id) has no reply running: send it a message with `harmony send`"
    }
  }
}
