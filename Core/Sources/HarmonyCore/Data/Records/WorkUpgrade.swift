/// How a chat became Work: `conversations.upgrade` (docs/DATA.md, Where a
/// conversation works). Nil on every conversation that did not switch.
public struct WorkUpgrade: Codable, Sendable, Equatable {
  /// The reply that called `switch_to_work`: the switch follows it.
  public var after: String
  /// Why the model switched, in one line the person sees.
  public var reason: String
  /// When it switched, in milliseconds since 1970.
  public var at: Int64

  public init(after: String, reason: String, at: Int64) {
    self.after = after
    self.reason = reason
    self.at = at
  }
}
