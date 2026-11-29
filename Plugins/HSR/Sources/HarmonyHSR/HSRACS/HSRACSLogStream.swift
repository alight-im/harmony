// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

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
