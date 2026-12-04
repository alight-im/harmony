// HSR script SDK: part of the HarmonyHSR module every Work script imports.
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

extension HSR {
  /// Sub-agents of this conversation (docs/DATA.md, Sub-agents).
  public static var agents: HSRAgents { HSRAgents() }

  /// The models a sub-agent may use, at most 12: with `matching`, the ones
  /// it names, found without the exact string ("luna 6" finds `Luna-6.0`),
  /// best first. Each is `provider/model`, its name and the efforts it
  /// takes. A sub-agent uses your own model unless you give it another, so
  /// list only when the person names one.
  public static func models(matching: String? = nil) throws -> [HSRModel] {
    try HSRRemoteCall.call(
      plugin: "HSR", operation: "models.list", request: HSRAgentRequest(text: matching), as: [HSRModel].self)
  }
}

/// Starts, follows, steers and stops sub-agents: Work conversations of their
/// own, in this Work folder, that take parts of the task and report back on
/// their own when they end (docs/DATA.md, Sub-agents).
public struct HSRAgents: Sendable {
  /// Starts a sub-agent named `name` on `task`, a self-contained brief (it
  /// sees only this). Without `model` it runs on your own model and effort;
  /// give `model` (`provider/model`, or what the person called it, as
  /// `HSR.models(matching:)` finds it) only when the person asked for
  /// another. Set `effort` only when the person asked for one: without it
  /// the sub-agent takes yours when its model has it, else its model's
  /// default. It works in a mount of its own that starts with your local
  /// changes, unless the account turned that off; `sharesFolder` true puts it
  /// in your folder, false gives it a mount. Answers the sub-agent's id.
  public func spawn(
    name: String, task: String, model: String? = nil, effort: String? = nil, sharesFolder: Bool? = nil
  ) throws -> String {
    try call(
      "agents.spawn",
      HSRAgentRequest(name: name, text: task, model: model, effort: effort, sharesFolder: sharesFolder),
      as: String.self)
  }

  /// The files in sub-agent `agent`'s own mount that differ from your folder,
  /// deleted ones included, as paths in the folder.
  public func changes(_ agent: String) throws -> [String] {
    try call("agents.changes", HSRAgentRequest(agent: agent), as: [String].self)
  }

  /// The text of `path` in sub-agent `agent`'s own mount; nil when it is not
  /// there.
  public func read(_ agent: String, _ path: String) throws -> String? {
    try call("agents.read", HSRAgentRequest(agent: agent, text: path), as: String?.self)
  }

  /// Waits until sub-agent `agent` is idle or `seconds` pass (30 by
  /// default, 1 to 300), then answers its state, last reply and failure.
  public func wait(_ agent: String, seconds: Int = 30) throws -> HSRAgentStatus {
    try call("agents.wait", HSRAgentRequest(agent: agent, seconds: seconds), as: HSRAgentStatus.self)
  }

  /// Steers sub-agent `agent` with `text`, whatever its state: a working one
  /// reads it immediately by default, an idle one gets it as its next
  /// message. Set `interrupts` to false to wait for the next step.
  public func message(_ agent: String, _ text: String, interrupts: Bool = true) throws {
    _ = try call("agents.message", HSRAgentRequest(agent: agent, text: text, interrupts: interrupts), as: Bool.self)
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
