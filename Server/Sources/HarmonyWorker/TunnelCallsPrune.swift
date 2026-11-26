/// Arguments of `harmony-tunnel-calls-prune`: calls that ended before
/// `before` are deleted.
struct TunnelCallsPrune: Codable, Sendable {
  var before: Int64
}
