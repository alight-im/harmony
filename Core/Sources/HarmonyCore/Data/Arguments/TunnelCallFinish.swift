/// Arguments of `harmony-tunnel-call-finish`: a running call's answer.
public struct TunnelCallFinish: Codable, Sendable, Equatable {
  public var call: String
  public var output: String
  /// The HSR functions the script loaded with `HSR.loadTools`, as called;
  /// nil when it loaded none (PLUGIN_ARCHITECTURE.md, Tool discovery).
  public var loaded: [String]?
  /// Whether a workspace sync failed; nil for calls from older agents.
  public var failed: Bool?
  public var at: Int64

  public init(call: String, output: String, loaded: [String]? = nil, at: Int64, failed: Bool? = nil) {
    self.call = call
    self.output = output
    self.loaded = loaded
    self.failed = failed
    self.at = at
  }
}
