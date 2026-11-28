// Part of the `HSRACS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// One log stream of the `GET v1/logs` index: its group, its name and how many events it holds.
public struct HSRACSLogStream: Codable, Sendable, Equatable {
  /// The log group, such as `instances`.
  public var group: String
  /// The stream, such as an instance id.
  public var stream: String
  /// How many events it holds.
  public var events: Int

  /// A LogStream from its parts.
  public init(group: String, stream: String, events: Int) {
    self.group = group
    self.stream = stream
    self.events = events
  }
}
