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
    /// A Work folder's path; nil for where the person last worked.
    var folder: String?

    static var ktenSchema: KtenSchema {
      .object(fields: [
        KtenField("reason", schema: .string),
        KtenField("folder", schema: .optional(.string), required: false),
      ])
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
    conversation?.kind == .chat && conversation?.parent == nil
  }

  var tool: AgentTool<Input, String> {
    AgentTool(name: Self.name) { input in try await switchToWork(input) }
  }

  /// Switches the chat, and answers where it now works; a refused switch is
  /// answered with the person's folders and changes nothing.
  private func switchToWork(_ input: Input) async throws -> String {
    let record: ConversationRecord
    do {
      record = try await server.call(
        .workSwitch,
        WorkSwitchArguments(
          owner: owner, conversation: conversation, reply: reply, folder: input.folder,
          reason: input.reason, at: now()),
        answer: ConversationRecord.self)
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      logger.notice(
        "switch_to_work refused", metadata: ["conversation": "\(conversation)", "error": "\(error)"])
      return "Not switched: \(error)\n\n\(try await folderList())"
    }
    await handoff.request()
    return try await place(of: record)
  }

  /// Where `record` now works, as the tool answers it.
  private func place(of record: ConversationRecord) async throws -> String {
    guard let path = record.folder else { return "Switched to Work on Cloud, with no computer tools." }
    let owner = owner
    let (folders, devices) = try await WorkerReads.read(database) { rows in
      (
        try await rows.all(WorkFolderRecord.self, where: [.equals("owner", owner)]),
        try await rows.all(TunnelDeviceRecord.self, where: [.equals("owner", owner)])
      )
    }
    let device = folders.first { $0.path == path }?.device
    let computer = device.flatMap { id in devices.first { $0.device == id }?.name } ?? "Cloud"
    return "Switched to Work in `\(path)` on \(computer)."
  }

  /// The person's Work folders, one line each, for a refused switch.
  private func folderList() async throws -> String {
    let owner = owner
    let folders = try await WorkerReads.read(database) { rows in
      try await rows.all(WorkFolderRecord.self, where: [.equals("owner", owner)])
    }
    guard !folders.isEmpty else { return "The person has no Work folders; leave out `folder` to work on Cloud." }
    return "The person's Work folders:\n" + folders.map { "- `\($0.path)`" }.sorted().joined(separator: "\n")
  }
}
