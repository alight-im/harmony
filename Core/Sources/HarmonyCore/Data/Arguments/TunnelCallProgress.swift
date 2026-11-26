/// `harmony-tunnel-call-progress`: a running call's live output so far
/// (docs/DATA.md, Background jobs).
public struct TunnelCallProgress: Codable, Sendable, Equatable {
  public var call: String
  /// The live output; the server keeps its last ``TunnelCallRecord/liveOutputLimit`` characters.
  public var output: String
  public var at: Int64

  public init(call: String, output: String, at: Int64) {
    self.call = call
    self.output = output
    self.at = at
  }
}
