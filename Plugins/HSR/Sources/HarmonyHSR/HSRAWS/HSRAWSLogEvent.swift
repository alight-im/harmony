// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// One CloudWatch Logs event.
public struct HSRAWSLogEvent: Codable, Sendable, Equatable {
  /// The log stream it belongs to.
  public var stream: String
  /// When it happened, in milliseconds since 1970.
  public var timestamp: Int
  /// The event's text.
  public var message: String

  /// A LogEvent from its parts.
  public init(stream: String, timestamp: Int, message: String) {
    self.stream = stream
    self.timestamp = timestamp
    self.message = message
  }
}
