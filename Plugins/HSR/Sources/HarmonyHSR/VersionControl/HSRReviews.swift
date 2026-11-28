/// The account's code reviews, for Work scripts (docs/REVIEW.md, Requesting
/// a review). Harmony runs them; a script asks for one and follows it.
public struct HSRReviews: Sendable {
  /// Asks Harmony to review a change and answers the review's id: a new
  /// review, or the one already running for that change.
  ///
  /// - Parameters:
  ///   - system: The version control system: `cairn`, `github`, `git`.
  ///   - repository: `tessera`, `owner/name`, or a folder for git.
  ///   - change: A changeset request, a pull request number, a branch.
  public func request(system: String, repository: String, change: String) throws -> String {
    try HSRRemoteCall.call(
      plugin: "HSR", operation: "reviews.request",
      request: HSRChangeReference(system: system, repository: repository, change: change), as: String.self)
  }

  /// One review: its state and, once decided, its decision.
  public func read(_ id: String) throws -> HSRCodeReview {
    try HSRRemoteCall.call(plugin: "HSR", operation: "reviews.read", request: HSRReviewID(id: id), as: HSRCodeReview.self)
  }

  /// The account's newest 50 reviews, without their findings' code.
  public func list() throws -> [HSRCodeReview] {
    try HSRRemoteCall.call(plugin: "HSR", operation: "reviews.list", request: HSRNoArguments(), as: [HSRCodeReview].self)
  }
}

/// A review's id, in a call.
public struct HSRReviewID: Codable, Sendable {
  public var id: String
  public init(id: String) { self.id = id }
}

extension HSR {
  /// The account's code reviews (docs/REVIEW.md).
  public static var reviews: HSRReviews { HSRReviews() }
}
