/// Details for a Team creation review.
public struct HSRAlightTeam: Codable, Equatable, Sendable {
  /// Team handle without an @.
  public let handle: String
  /// Display name.
  public let name: String
  /// Owner profile ID or the tunnel's profile when omitted.
  public let account: String?

  /// Prepare a Team description.
  public init(handle: String, name: String, account: String?) {
    self.handle = handle
    self.name = name
    self.account = account
  }
}

/// A display-name change for one existing organization.
public struct HSRAlightRename: Codable, Equatable, Sendable {
  /// Stable organization ID from organizations().
  public let id: String
  /// The requested display name.
  public let name: String
  /// Profile performing the change, defaulting to the tunnel profile.
  public let account: String?

  /// Prepare a change by stable ID.
  public init(id: String, name: String, account: String?) {
    self.id = id
    self.name = name
    self.account = account
  }
}

/// A pending request. Never treat a preview as a completed change.
public struct HSRAlightReview: Codable, Equatable, Sendable {
  /// Single-use review identifier, valid only in this chat.
  public let id: String
  /// Show this verbatim as the entire reply and wait for the user.
  public let review: String

  /// Construct a review for the chat.
  public init(id: String, review: String) {
    self.id = id
    self.review = review
  }
}

/// Confirmation returned after the approved action completes.
public struct HSRAlightReceipt: Codable, Equatable, Sendable {
  /// The name of the completed operation.
  public let operation: String
  /// The affected account or Team ID. Login leaves the browser identity private.
  public let reference: String?

  /// Construct a confirmation.
  public init(operation: String, reference: String?) {
    self.operation = operation
    self.reference = reference
  }
}
