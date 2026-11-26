/// Arguments of `harmony-tunnel-call-claim`: the agent takes a queued call.
public struct TunnelCallClaim: Codable, Sendable, Equatable {
  public var call: String
  public var at: Int64

  public init(call: String, at: Int64) {
    self.call = call
    self.at = at
  }
}
