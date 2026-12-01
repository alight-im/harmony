#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

extension HSR {
  /// Sub-agents of this conversation (docs/DATA.md, Sub-agents).
  public static var agents: HSRAgents { HSRAgents() }

  /// The models a sub-agent may use: each available provider's models, with
  /// the efforts they take.
  public static func models() throws -> [HSRModel] {
    try HSRRemoteCall.call(plugin: "HSR", operation: "models.list", request: HSRNoArguments(), as: [HSRModel].self)
  }
}

/// Starts, follows, steers and stops sub-agents: Work conversations of their
/// own, in this Work folder, that take parts of the task and report back on
/// their own when they end (docs/DATA.md, Sub-agents).
public struct HSRAgents: Sendable {
  /// Starts a sub-agent named `name` on `task`, a self-contained brief (it
  /// sees only this), with `model` as `provider/model` from `HSR.models()`.
  /// Set `effort` only when the person asked for one; without it the
  /// model's default. Answers the sub-agent's id.
  public func spawn(name: String, task: String, model: String, effort: String? = nil) throws -> String {
    try call("agents.spawn", HSRAgentRequest(name: name, text: task, model: model, effort: effort), as: String.self)
  }

  /// Waits until sub-agent `agent` is idle or `seconds` pass (30 by
  /// default, 1 to 300), then answers its state, last reply and failure.
  public func wait(_ agent: String, seconds: Int = 30) throws -> HSRAgentStatus {
    try call("agents.wait", HSRAgentRequest(agent: agent, seconds: seconds), as: HSRAgentStatus.self)
  }

  /// Steers sub-agent `agent` with `text`, whatever its state: a working one
  /// reads it at its next step, an idle one (ended or stopped) gets it as its
  /// next message.
  public func message(_ agent: String, _ text: String) throws {
    _ = try call("agents.message", HSRAgentRequest(agent: agent, text: text), as: Bool.self)
  }

  /// Stops sub-agent `agent`'s reply; it can be steered again later.
  public func stop(_ agent: String) throws {
    _ = try call("agents.stop", HSRAgentRequest(agent: agent), as: Bool.self)
  }

  /// Every sub-agent this conversation started, ended ones included.
  public func list() throws -> [HSRAgentStatus] {
    try call("agents.list", HSRAgentRequest(), as: [HSRAgentStatus].self)
  }

  private func call<Response: Decodable>(
    _ operation: String, _ request: HSRAgentRequest, as response: Response.Type
  ) throws -> Response {
    try HSRRemoteCall.call(plugin: "HSR", operation: operation, request: request, as: response)
  }
}
