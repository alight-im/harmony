/// `harmony-tunnel-call-progress`: a running call's live output so far
/// (docs/DATA.md, Background jobs).
public struct TunnelCallProgress: Codable, Sendable, Equatable {
  public var call: String
  /// The live output; the server keeps its last ``TunnelCallRecord/liveOutputLimit`` characters.
  public var output: String
  public var at: Int64
  /// A monitor's lines printed since the last progress, complete lines only;
  /// nil for any other call (docs/DATA.md, Monitor scripts).
  public var lines: [String]?
  /// Monotonic batch number for monitor lines; retries reuse the same value.
  public var sequence: Int64?

  public init(call: String, output: String, at: Int64, lines: [String]? = nil, sequence: Int64? = nil) {
    self.call = call
    self.output = output
    self.at = at
    self.lines = lines
    self.sequence = sequence
  }
}
