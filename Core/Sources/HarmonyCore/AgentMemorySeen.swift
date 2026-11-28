/// The memory changes a conversation's transcript has been told: every
/// `memory_history` entry numbered from `from` up to, not including, `to`,
/// except those the conversation caused itself, which its model saw happen
/// (docs/DATA.md, Memory in prompts).
///
/// It is kept with the transcript, so a branch made from an earlier message
/// knows only what its own messages were told, and the transcript is never
/// searched for what it holds.
public struct AgentMemorySeen: Codable, Sendable, Equatable {
  /// The first entry the transcript's notes cover.
  public var from: Int64
  /// The entry after the last one they cover.
  public var to: Int64

  public init(from: Int64, to: Int64) {
    self.from = from
    self.to = to
  }

  /// Whether the transcript has been told `entry`.
  public func covers(_ entry: Int64) -> Bool {
    from <= entry && entry < to
  }
}
