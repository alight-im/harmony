/// Destination of a conversation move.
public struct HSRMailMove: Codable, Sendable {
  /// Identifier of this account's copy.
  public let threadID: String
  /// Requested destination.
  public let folder: HSRMailFolder
}

/// Draft content only. The tunnel supplies the submission ID and the service determines the sender.
public struct HSRMailComposition: Codable, Sendable {
  /// Existing conversation when replying.
  public let threadID: String?
  /// Explicit addresses only.
  public let to: [String]
  /// Single-line subject.
  public let subject: String
  /// Plain text.
  public let body: String
}

/// A proposed change. No action has been committed.
public struct HSRMailPreview: Codable, Sendable, Identifiable {
  /// Pass this value to confirm after the user agrees.
  public let id: String
  /// Use this exact fenced text as the entire Work reply. Add no other text.
  public let review: String

  /// Returns a review tied to a single action on the computer running Work.
  public init(id: String, review: String) {
    self.id = id
    self.review = review
  }
}

/// The result of an approved change.
public struct HSRMailReceipt: Codable, Sendable {
  /// The operation Mail accepted.
  public let operation: String
  /// The claimed address, affected conversation ID or submitted message ID.
  public let reference: String

  /// Records a service acceptance, which does not guarantee external delivery.
  public init(operation: String, reference: String) {
    self.operation = operation
    self.reference = reference
  }
}
