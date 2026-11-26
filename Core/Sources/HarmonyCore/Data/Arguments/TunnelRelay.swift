import Foundation

/// `harmony-tunnel-relay`: one HSR host request forwarded to another of the
/// account's machines (PLUGIN_ARCHITECTURE.md, Calls on another machine).
public struct TunnelRelay: Codable, Sendable, Equatable {
  /// The call's id, made by the caller so it can follow the call.
  public var call: String
  /// The target's machine id.
  public var machine: String
  /// The conversation whose Work folder on the target the request runs in;
  /// nil for none.
  public var conversation: String?
  /// The HSR host request, as the HSR host reads it.
  public var request: Data
  public var timeout: Int64?
  public var at: Int64

  public init(call: String, machine: String, conversation: String?, request: Data, timeout: Int64?, at: Int64) {
    self.call = call
    self.machine = machine
    self.conversation = conversation
    self.request = request
    self.timeout = timeout
    self.at = at
  }
}

/// `harmony-tunnel-call`: one call by id.
public struct TunnelCallTarget: Codable, Sendable, Equatable {
  public var call: String

  public init(call: String) { self.call = call }
}
