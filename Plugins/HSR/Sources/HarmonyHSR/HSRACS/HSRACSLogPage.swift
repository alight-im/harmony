/// A bounded page in stream order.
public struct HSRACSLogPage: Codable, Sendable, Equatable {
  /// Returned events.
  public let events: [HSRACSLogEvent]
  /// Cursor for the next page, including when a filter matched no events.
  public let next: Int
}
