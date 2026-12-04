/// One recorded log event.
public struct HSRACSLogEvent: Codable, Sendable, Equatable {
  /// Stable sequence number in its stream.
  public let seq: Int
  /// Recording time in ISO 8601.
  public let at: String
  /// Recorded text.
  public let line: String
}
