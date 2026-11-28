// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, imported once its tools are loaded (PLUGIN_ARCHITECTURE.md,
// Tool discovery).

/// An EC2 instance's state before and after a start, stop or terminate.
public struct HSRAWSInstanceStateChange: Codable, Sendable, Equatable {
  /// The instance id.
  public var id: String
  /// Its state before.
  public var previousState: String
  /// Its state now.
  public var currentState: String

  /// A InstanceStateChange from its parts.
  public init(id: String, previousState: String, currentState: String) {
    self.id = id
    self.previousState = previousState
    self.currentState = currentState
  }
}
