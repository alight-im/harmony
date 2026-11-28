/// Whether a review approves a change (docs/REVIEW.md).
public enum ReviewVerdict: String, Codable, Sendable, Hashable {
  case approve
  case requestChanges

  /// The word the review XML form uses: `approve` or `request-changes`.
  public var xmlName: String {
    switch self {
    case .approve: "approve"
    case .requestChanges: "request-changes"
    }
  }

  /// The verdict the review XML form names, or nil for another word.
  public init?(xmlName: String) {
    switch xmlName {
    case "approve": self = .approve
    case "request-changes": self = .requestChanges
    default: return nil
    }
  }
}
