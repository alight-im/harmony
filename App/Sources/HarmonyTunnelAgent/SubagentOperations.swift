import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyHSR

/// `HSR.agents` and `HSR.models()` for a script on this computer: done with
/// the owner's own functions through the computer's connection
/// (docs/DATA.md, Sub-agents).
struct SubagentOperations: Sendable {
  let connection: HarmonyConnection
  /// The conversation the script works for, whose sub-agents these are.
  let conversation: String?

  /// Runs `operation` and answers its result's JSON.
  func perform(_ operation: String, payload: Data) async throws -> Data {
    let request = try JSONDecoder().decode(HSRAgentRequest.self, from: payload)
    if operation == "models.list" {
      let found = ModelSearch.find(request.text, in: try await models())
      return try JSONEncoder().encode(found.map { HSRModel(id: $0.id, name: $0.name, efforts: $0.efforts) })
    }
    guard let conversation else { throw SubagentError.noConversation }
    switch operation {
    case "agents.spawn": return try JSONEncoder().encode(try await spawn(request, parent: conversation))
    case "agents.wait": return try JSONEncoder().encode(try await wait(request, parent: conversation))
    case "agents.message":
      try await message(request, parent: conversation)
      return try JSONEncoder().encode(true)
    case "agents.stop":
      try await stop(request, parent: conversation)
      return try JSONEncoder().encode(true)
    case "agents.list":
      let agents = try await synced(connection.subagents(conversation))
      return try JSONEncoder().encode(agents.map { Self.status(of: $0, reply: nil) })
    default: throw SubagentError.unsupported(operation)
    }
  }

  /// Every model the account can use.
  private func models() async throws -> [ModelChoice] {
    ModelChoice.all(in: try await synced(connection.models()))
  }

  private func spawn(_ request: HSRAgentRequest, parent: String) async throws -> String {
    guard let name = request.name, !name.isEmpty else { throw SubagentError.missing("name") }
    guard let task = request.text, !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw SubagentError.missing("task")
    }
    // By default a sub-agent is the agent itself: its model and effort.
    let own = try await synced(connection.conversation(parent))
    let available = try await models()
    let chosen: ModelChoice
    if let model = request.model {
      guard let found = ModelSearch.resolve(model, in: available) else { throw SubagentError.unknownModel(model) }
      chosen = found
    } else {
      // A conversation left on the default model runs on the home model.
      let fallback = try await synced(connection.preferences()).homeModel
      guard let route = own?.modelRoute ?? fallback,
        let found = available.first(where: { $0.id == "\(route.provider)/\(route.model)" })
      else { throw SubagentError.missing("model (this conversation's own model is not available)") }
      chosen = found
    }
    let effort: String?
    if let asked = request.effort {
      guard chosen.efforts.contains(asked) else { throw SubagentError.unknownEffort(asked, chosen.id, chosen.efforts) }
      effort = asked
    } else {
      effort = own?.thinking.flatMap { chosen.efforts.contains($0) ? $0 : nil }
    }
    let parts = chosen.id.split(separator: "/", maxSplits: 1).map(String.init)
    let id = UUID().uuidString.lowercased()
    _ = try await connection.send(SendMessage(
      command: UUID().uuidString.lowercased(), conversation: id,
      newConversation: NewConversation(title: name, kind: .work, parent: parent),
      message: UUID().uuidString.lowercased(), parent: nil, text: task,
      modelRoute: ModelRoute(provider: parts[0], model: parts[1]), thinking: effort,
      at: TunnelAgent.now()))
    return String(id.prefix(8))
  }

  /// Follows the sub-agent until it is idle or the seconds pass, then
  /// answers where it stands with its last reply.
  private func wait(_ request: HSRAgentRequest, parent: String) async throws -> HSRAgentStatus {
    let agent = try await resolve(request.agent, parent: parent)
    let seconds = min(max(request.seconds ?? 30, 1), 300)
    let latest = try await withThrowingTaskGroup(of: ConversationRecord?.self) { group in
      group.addTask {
        for try await snapshot in connection.conversation(agent.conversation) {
          if let record = snapshot.value, record.runState == .idle { return record }
        }
        return nil
      }
      group.addTask {
        try await Task.sleep(for: .seconds(seconds))
        return nil
      }
      defer { group.cancelAll() }
      return try await group.next() ?? nil
    }
    let current: ConversationRecord
    if let latest {
      current = latest
    } else {
      current = try await synced(connection.conversation(agent.conversation)) ?? agent
    }
    return Self.status(of: current, reply: try await lastReply(of: current.conversation))
  }

  private func message(_ request: HSRAgentRequest, parent: String) async throws {
    let agent = try await resolve(request.agent, parent: parent)
    guard let text = request.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw SubagentError.missing("text")
    }
    let fromMain = "From the main agent: \(text)"
    if try await connection.steer(SteerMessage(
      conversation: agent.conversation, text: fromMain, at: TunnelAgent.now(),
      message: UUID().uuidString.lowercased(), interrupts: request.interrupts))
    {
      return
    }
    // Idle: ended or stopped, so the message starts its next reply.
    _ = try await connection.send(SendMessage(
      command: UUID().uuidString.lowercased(), conversation: agent.conversation,
      message: UUID().uuidString.lowercased(), parent: agent.activeLeaf, text: fromMain, at: TunnelAgent.now()))
  }

  private func stop(_ request: HSRAgentRequest, parent: String) async throws {
    let agent = try await resolve(request.agent, parent: parent)
    guard agent.runState != .idle else { return }
    _ = try await connection.stop(StopReply(
      command: UUID().uuidString.lowercased(), conversation: agent.conversation, at: TunnelAgent.now()))
  }

  /// The parent's sub-agent whose id starts with `agent`.
  private func resolve(_ agent: String?, parent: String) async throws -> ConversationRecord {
    let wanted = (agent ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "` ")).lowercased()
    guard !wanted.isEmpty else { throw SubagentError.missing("agent") }
    let agents = try await synced(connection.subagents(parent))
    guard let found = agents.first(where: { $0.conversation.hasPrefix(wanted) }) else {
      throw SubagentError.unknownAgent(wanted)
    }
    return found
  }

  /// The sub-agent's newest assistant message, at most 4,000 characters.
  private func lastReply(of conversation: String) async throws -> String? {
    let messages = try await synced(connection.messages(in: conversation))
    guard let last = messages.filter({ $0.role == .assistant }).max(by: { $0.created < $1.created }) else { return nil }
    return TunnelCallRecord.clipped(last.text)
  }

  private static func status(of agent: ConversationRecord, reply: String?) -> HSRAgentStatus {
    HSRAgentStatus(
      id: String(agent.conversation.prefix(8)), name: agent.title,
      state: agent.runState == .idle ? "idle" : "working", reply: reply, failure: agent.failure)
  }

  /// A query's first value the server confirmed.
  private func synced<Value: Decodable & Sendable>(_ query: LiveQuery<Value>) async throws -> Value {
    for try await snapshot in query where snapshot.isSynced { return snapshot.value }
    throw SubagentError.queryEnded
  }
}

/// Why an `HSR.agents` operation could not be done.
enum SubagentError: Error, Sendable, LocalizedError {
  case noConversation
  case unsupported(String)
  case missing(String)
  case unknownModel(String)
  case unknownEffort(String, String, [String])
  case unknownAgent(String)
  case queryEnded

  var errorDescription: String? {
    switch self {
    case .noConversation: "Sub-agents need a conversation; this call has none."
    case .unsupported(let operation): "\(operation) is not a sub-agent operation."
    case .missing(let field): "Give the sub-agent's \(field)."
    case .unknownModel(let model): "No available model \(model); HSR.models() lists them as provider/model."
    case .unknownEffort(let effort, let model, let efforts):
      "\(model) takes no effort \(effort); it takes \(efforts.isEmpty ? "none" : efforts.joined(separator: ", "))."
    case .unknownAgent(let agent): "This conversation has no sub-agent \(agent); HSR.agents.list() lists them."
    case .queryEnded: "The query ended before the server answered."
    }
  }
}
