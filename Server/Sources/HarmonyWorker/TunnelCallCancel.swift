/// Arguments of `harmony-tunnel-call-cancel`: the call to stop.
struct TunnelCallCancel: Codable, Sendable {
  var owner: String
  var call: String
  var at: Int64
}
