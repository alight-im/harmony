import ArgumentParser
import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyTunnelConfiguration

/// `harmony send <conv|--new> "text"`: sends as the account and prints the
/// reply as it streams; exits when the reply ends, non-zero when it failed
/// (docs/CLI.md, Live debugging).
struct SendCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "send",
    abstract: "Send a message as the account and print the reply as it streams.",
    discussion: """
      By rule, an agent sends on GPT 6 Luna (--model openAI/gpt-6-luna) unless the person asked for \
      another model. `harmony send --new "text"` starts a chat; add --work <folder> for a Work \
      conversation in that Work folder.
      """
  )

  @Argument(help: "The conversation (an id, the start of one, or a title fragment) and the text; only the text with --new.")
  var arguments: [String]

  @Flag(help: "Start a new conversation.")
  var new = false

  @Option(help: "The model, as provider/model (openAI/gpt-6-luna).")
  var model: String?

  @Option(help: "The reasoning effort, such as low, medium or high.")
  var thinking: String?

  @Option(help: "With --new: a Work conversation in this Work folder (its path).")
  var work: String?

  @Option(help: "With --work: the computer the folder is on, when the path is on several.")
  var device: String?

  @Option(help: "With --new: the title; the start of the text without one.")
  var title: String?

  @Flag(help: "Return once the message is sent, without following the reply.")
  var noWait = false

  @OptionGroup var connection: AccountConnectionOptions
  @OptionGroup var output: OutputOptions

  func validate() throws {
    if new {
      guard arguments.count == 1 else { throw ValidationError("with --new, pass only the text") }
    } else {
      guard arguments.count == 2 else { throw ValidationError("pass the conversation and the text, or --new and the text") }
      guard work == nil else { throw ValidationError("--work starts a new conversation; add --new") }
    }
    if let model { _ = try ModelChoice(model) }
  }

  func run() async throws {
    let text = arguments.last ?? ""
    let target = new ? nil : ConversationReference(text: arguments[0])
    let route = try model.map { try ModelChoice($0).route }
    let thinking = thinking
    let folder = work
    let device = device.map(TunnelDeviceReference.init(text:))
    let title = title ?? String(text.prefix(60))
    let noWait = noWait
    let json = output.json
    let outcome = try await connection.resolve().connect(timeout: nil) { connection in
      let conversation: String
      let parent: String?
      var newConversation: NewConversation?
      var before: [MessageRecord] = []
      if let target {
        let record = try await target.resolve(on: connection)
        conversation = record.conversation
        parent = record.activeLeaf
        before = try await connection.messages(in: conversation).synced()
      } else {
        conversation = UUID().uuidString.lowercased()
        parent = nil
        if let folder {
          let computer = try await WorkFolderPlace.device(for: folder, named: device, on: connection)
          newConversation = NewConversation(title: title, kind: .work, folder: folder, device: computer)
        } else if let picked = try ComputerPick.stored().device {
          // The machine last picked on this device (`harmony cloud use`);
          // Cloud until one is picked (docs/DATA.md, Where a conversation works).
          let first = try await connection.workFolders().synced().first { $0.device == picked }?.path
          newConversation = NewConversation(title: title, folder: first, device: picked)
        } else {
          newConversation = NewConversation(title: title)
        }
      }
      let sent = try await connection.send(SendMessage(
        command: UUID().uuidString.lowercased(), conversation: conversation, newConversation: newConversation,
        message: UUID().uuidString.lowercased(), parent: parent, text: text, modelRoute: route, thinking: thinking,
        at: millisecondsNow()))
      if noWait { return SendResult(conversation: conversation, message: sent.answered, outcome: nil) }
      if !json { print("conversation \(conversation)") }
      let outcome = try await followReply(
        in: conversation, on: connection, before: Set(before.map(\.message)),
        printer: ReplyPrinter(baseline: before, json: json))
      return SendResult(conversation: conversation, message: sent.answered, outcome: outcome)
    }
    if noWait {
      try output.print(["conversation": outcome.conversation, "message": outcome.message]) {
        "conversation \(outcome.conversation)\nmessage \(outcome.message)"
      }
    }
    try outcome.outcome?.check()
  }
}

/// What `send` did: where it sent and, when it followed the reply, how the reply ended.
struct SendResult: Sendable {
  var conversation: String
  var message: String
  var outcome: ReplyOutcome?
}

/// A `--model provider/model` argument.
struct ModelChoice {
  var route: ModelRoute

  init(_ text: String) throws {
    let parts = text.split(separator: "/", maxSplits: 1).map(String.init)
    guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else {
      throw ValidationError("--model is provider/model, such as openAI/gpt-6-luna")
    }
    route = ModelRoute(provider: parts[0], model: parts[1])
  }
}
