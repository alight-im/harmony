import AI

extension ReasoningEffort {
  /// The effort for a conversation's thinking level, as the catalog offers
  /// it (`low`, `medium`, `high` and the like); nil for one the SDK does not
  /// know, which leaves the model's default.
  public init?(thinking: String) {
    switch thinking.lowercased() {
    case "off", "none", "instant": self = .off
    case "minimal": self = .minimal
    case "low": self = .low
    case "medium": self = .medium
    case "high": self = .high
    case "xhigh": self = .xhigh
    case "max": self = .max
    default: return nil
    }
  }
}
