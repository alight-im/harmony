/// A temporary conversation: it stays out of history and teaches memory
/// nothing until the person saves it (`conversations.temporary`).
public enum TemporaryChat: String, Codable, Sendable, CaseIterable {
  /// Replies still read memory, but cannot change it.
  case personalized
  /// Replies get no memory at all.
  case unpersonalized
}
