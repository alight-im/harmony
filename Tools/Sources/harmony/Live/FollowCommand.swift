import Foundation
import ArgumentParser
import HarmonyClient
import HarmonyCore

/// `harmony follow <conv>`: streams whatever happens in a conversation from
/// now on, until interrupted.
struct FollowCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "follow",
    abstract: "Stream what happens in a conversation until interrupted."
  )

  @Argument(help: "The conversation: an id, the start of one, or a title fragment.")
  var conversation: String

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func run() async throws {
    let reference = ConversationReference(text: conversation)
    let json = output.json
    try await connection.resolve().connect(timeout: nil) { connection in
      let record = try await reference.resolve(on: connection)
      if !json { print(record.summaryLine) }
      let baseline = try await connection.messages(in: record.conversation).synced()
      var printer = ReplyPrinter(baseline: baseline, json: json)
      var runState = record.runState
      let _: Never = try await watchConversation(record.conversation, on: connection) { change in
        switch change {
        case .conversation(let row):
          if let row, row.runState != runState, !json {
            runState = row.runState
            print("[\(row.runState.rawValue)]" + (row.failure.map { " \($0)" } ?? ""))
          }
        case .messages(let messages): try printer.show(messages)
        case .failed(let error): throw error
        }
        return nil
      }
    }
  }
}
