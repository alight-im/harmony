/// One Work conversation a review runs in (docs/REVIEW.md, Review sessions).
public struct ReviewSession: Codable, Sendable, Hashable {
  /// What the session does for its review.
  public enum Role: String, Codable, Sendable, Hashable {
    /// One independent review.
    case reviewer
    /// The final review, which reads every reviewer's.
    case judge
  }

  public var conversation: String
  public var role: Role
  /// The reviewer's number, from 1; 0 for the final review.
  public var number: Int
  public var model: ModelRoute

  public init(conversation: String, role: Role, number: Int, model: ModelRoute) {
    self.conversation = conversation
    self.role = role
    self.number = number
    self.model = model
  }
}
