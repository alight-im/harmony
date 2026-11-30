import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyHSR

/// `HSR.reviews` for a script on this computer: asks for and reads the
/// account's code reviews through the computer's connection
/// (docs/REVIEW.md, Requesting a review).
struct ReviewOperations: Sendable {
  let connection: HarmonyConnection

  /// Runs `operation` and answers its result's JSON.
  func perform(_ operation: String, payload: Data) async throws -> Data {
    switch operation {
    case "reviews.request":
      let change = try JSONDecoder().decode(HSRChangeReference.self, from: payload)
      let review = try await connection.requestReview(ReviewRequest(
        review: UUID().uuidString.lowercased(),
        reference: ChangeReference(system: change.system, repository: change.repository, change: change.change),
        at: TunnelAgent.now()))
      return try JSONEncoder().encode(review)
    case "reviews.read":
      let target = try JSONDecoder().decode(HSRReviewID.self, from: payload)
      for try await snapshot in connection.codeReview(target.id) where snapshot.isSynced {
        guard let review = snapshot.value else { throw ReviewOperationError.noSuchReview(target.id) }
        return try JSONEncoder().encode(try Self.scriptReview(review))
      }
      throw ReviewOperationError.queryEnded
    case "serviceHooks.list":
      for try await snapshot in connection.hooks() where snapshot.isSynced {
        return try JSONEncoder().encode(snapshot.value.map(Self.scriptHook))
      }
      throw ReviewOperationError.queryEnded
    case "serviceHooks.read":
      let target = try JSONDecoder().decode(HSRServiceHookID.self, from: payload)
      for try await snapshot in connection.hooks() where snapshot.isSynced {
        guard let hook = snapshot.value.first(where: { $0.hook == target.hook }) else { throw ReviewOperationError.noSuchReview(target.hook) }
        return try JSONEncoder().encode(Self.scriptHook(hook))
      }
      throw ReviewOperationError.queryEnded
    case "reviews.list":
      for try await snapshot in connection.codeReviews() where snapshot.isSynced {
        return try JSONEncoder().encode(try snapshot.value.map(Self.scriptReview))
      }
      throw ReviewOperationError.queryEnded
    default:
      throw ReviewOperationError.unsupported(operation)
    }
  }

  /// A hook as scripts read it (docs/HOOKS.md, Control).
  static func scriptHook(_ hook: HookSummary) -> HSRServiceHook {
    HSRServiceHook(hook: hook.hook, actor: hook.actor, kind: hook.kind, review: hook.review, organization: hook.organization, seat: hook.seat, at: hook.at)
  }

  /// A review as scripts read it. Harmony's decision and publication have
  /// the HSR types' fields, so they cross as the same JSON.
  static func scriptReview(_ review: CodeReviewRecord) throws -> HSRCodeReview {
    HSRCodeReview(
      id: review.review,
      reference: HSRChangeReference(system: review.system, repository: review.repository, change: review.change),
      revision: review.revision, title: review.title, state: review.state.rawValue,
      decision: try review.decision.map { try JSONDecoder().decode(HSRReviewDecision.self, from: JSONEncoder().encode($0)) },
      publication: try review.publication.map {
        try JSONDecoder().decode(HSRReviewPublication.self, from: JSONEncoder().encode($0))
      },
      sessions: review.sessions.map(\.conversation), waiting: review.waiting, failure: review.failure)
  }
}

/// Why an `HSR.reviews` operation could not be done.
enum ReviewOperationError: Error, Sendable, LocalizedError {
  case unsupported(String)
  case noSuchReview(String)
  case queryEnded

  var errorDescription: String? {
    switch self {
    case .unsupported(let operation): "HSR.reviews has no operation \(operation)."
    case .noSuchReview(let id): "There is no code review \(id)."
    case .queryEnded: "The connection ended before the reviews were read."
    }
  }
}
