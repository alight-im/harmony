/// One argument of a tool call as the person reads it: its name, and its
/// value as text (``ToolCallText``).
public struct ToolCallField: Codable, Sendable, Equatable {
  public var name: String
  public var value: String

  public init(name: String, value: String) {
    self.name = name
    self.value = value
  }
}
