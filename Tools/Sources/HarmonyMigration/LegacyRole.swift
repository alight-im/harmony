/// A V1 message role.
enum LegacyRole: Sendable, Equatable {
  case system, user, assistant, tool

  /// The role named by a record's `role` variant; V1 reads anything else as `user`.
  init(_ value: LegacyValue?) {
    switch value?.tag {
    case "System": self = .system
    case "Assistant": self = .assistant
    case "Tool": self = .tool
    default: self = .user
    }
  }
}
