import HarmonyCore
import Kten
import KwiftDB
import Logging

/// The chat tool `switch_to_work`: the model switches its chat to Work and
/// hands the rest of the reply to a Work run (docs/DATA.md, Chats that
/// switch to Work).
struct WorkSwitchTool: Sendable {
  /// The tool's name, as the prompt library's `tool.switch_to_work` names it.
  static let name = "switch_to_work"

  /// The exact input schema offered to the model.
  struct Input: KtenSchemaProviding {
    /// One short line the person sees.
    var reason: String

    static var ktenSchema: KtenSchema {
      .object(fields: [KtenField("reason", schema: .string)])
    }
  }

  /// Whether a switch happened during the reply: the harness asks after each
  /// round's tools and hands off once it has.
  actor Handoff {
    private(set) var isRequested = false

    func request() { isRequested = true }
  }

  let owner: String
  let conversation: String
  /// The reply the tool runs in.
  let reply: String
  let database: Database
  let server: SyncServer
  let logger: Logger
  let now: @Sendable () -> Int64
  let handoff = Handoff()

  /// Whether a reply in `conversation` is offered the tool: a chat that is
  /// not a sub-agent.
  static func offered(to conversation: ConversationRecord?) -> Bool {
    conversation?.kind == .chat && conversation?.parent == nil && conversation?.botID == nil
  }

  var tool: AgentTool<Input, String> {
    AgentTool(name: Self.name) { input in try await switchToWork(input) }
  }

  /// Switches the chat, and answers where it now works; a refused switch
  /// is answered with why and changes nothing.
  private func switchToWork(_ input: Input) async throws -> String {
    let record: ConversationRecord
    do {
      record = try await server.call(
        .workSwitch,
        WorkSwitchArguments(owner: owner, conversation: conversation, reply: reply, reason: input.reason, at: now()),
        answer: ConversationRecord.self)
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      logger.notice(
        "switch_to_work refused", metadata: ["conversation": "\(conversation)", "error": "\(error)"])
      return "Not switched: \(error)"
    }
    await handoff.request()
    return try await place(of: record)
  }

  /// Where `record` now works, as the tool answers it: its folder on its
  /// computer.
  private func place(of record: ConversationRecord) async throws -> String {
    guard let device = record.device else {
      return record.folder.map { "Switched to Work in `\($0)` on Cloud, with no computer tools." }
        ?? "Switched to Work on Cloud, with no computer tools."
    }
    let owner = owner
    let name = try await WorkerReads.read(database) { rows in
      try await rows.find(TunnelDeviceRecord.Key(owner: owner, device: device))?.name
    }
    let computer = name ?? "a computer that is no longer set up"
    return record.folder.map { "Switched to Work in `\($0)` on \(computer)." }
      ?? "Switched to Work on \(computer), with no Work folder there."
  }
}
