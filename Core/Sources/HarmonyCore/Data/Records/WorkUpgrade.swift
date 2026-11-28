/// Who switched a chat to Work (docs/DATA.md, Chats that switch to Work).
public enum WorkUpgrader: String, Codable, Sendable {
  /// The person, by picking a folder in the chat's composer.
  case person
  /// The model, with the `switch_to_work` tool.
  case model
}

/// How a chat became Work: `conversations.upgrade` (docs/DATA.md, Chats that
/// switch to Work). Nil on every conversation that did not switch.
public struct WorkUpgrade: Codable, Sendable, Equatable {
  /// Who switched it.
  public var by: WorkUpgrader
  /// The message the switch follows: the reply that called
  /// `switch_to_work`, or the shown branch's last message when the person
  /// switched; nil in an empty chat.
  public var after: String?
  /// Why the model switched, in one line the person sees; nil from the person.
  public var reason: String?
  /// When it switched, in milliseconds since 1970.
  public var at: Int64

  public init(by: WorkUpgrader, after: String?, reason: String? = nil, at: Int64) {
    self.by = by
    self.after = after
    self.reason = reason
    self.at = at
  }
}
