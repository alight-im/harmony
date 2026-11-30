import Foundation
import HarmonyCore
import KwiftDB
import Logging

/// The hook review steps (docs/HOOKS.md, The pipeline for a hook review):
/// the snapshot comes from the caller and the decision goes back to it, with
/// the capability its `hook_requests` row keeps. Failed calls retry like
/// adapter calls (`harmony-review-call-failed` with no call).
extension ReviewCoordinator {
  func hookClient(_ review: CodeReviewRecord, origin: HookOrigin) async throws -> HookCallbackClient? {
    let hook = try await WorkerReads.read(database) { rows in
      try await rows.find(HookRequestRecord.Key(owner: review.owner, hook: origin.hook))
    }
    return hook.map { HookCallbackClient(callback: $0.callback) }
  }

  func hookSnapshot(_ review: CodeReviewRecord, origin: HookOrigin, at time: Int64) async throws {
    guard let client = try await hookClient(review, origin: origin) else {
      return try await fail(review, "The hook that asked for this review is gone.", at: time)
    }
    let snapshot: ChangeSnapshot
    do {
      snapshot = try await client.snapshot()
    } catch {
      return try await hookCallFailed(review, error.reason, at: time)
    }
    try await startReviewers(review, snapshot: snapshot, call: nil, at: time)
    await hookReport(review, origin: origin, HookCallbackClient.Result(review: review.review, revision: snapshot.revision, state: "running"))
  }

  func hookPublish(
    _ review: CodeReviewRecord, origin: HookOrigin, revision: String, decision: ReviewDecision, sessions: [String], at time: Int64
  ) async throws {
    guard let client = try await hookClient(review, origin: origin) else {
      return try await fail(review, "The hook that asked for this review is gone.", at: time)
    }
    let answer: HookCallbackClient.Answer
    do {
      answer = try await client.report(HookCallbackClient.Result(
        review: review.review, revision: revision, state: "published", decision: decision, sessions: sessions))
    } catch {
      return try await hookCallFailed(review, error.reason, at: time)
    }
    let superseded = answer.outcome == "superseded"
    let publication = superseded
      ? ReviewPublication(outcome: .superseded, url: nil, note: "\(origin.actor) has a newer revision; nothing was written.")
      : ReviewPublication(outcome: .published, url: nil, note: "Sent to \(origin.actor) as \(origin.subject).")
    try await server.call(.reviewPublished, ReviewPublishedStore(
      owner: review.owner, review: review.review, call: nil, publication: publication, at: time), answer: ReviewStepOutcome.self)
    Self.logger.info("hook review published", metadata: metadata(review).merging(
      ["caller": "\(origin.actor)", "outcome": "\(answer.outcome)"], uniquingKeysWith: { $1 }))
  }

  /// Tells the caller about a state the review reached; a failure to tell is
  /// logged, since the review itself goes on (the decision is retried).
  func hookReport(_ review: CodeReviewRecord, origin: HookOrigin, _ result: HookCallbackClient.Result) async {
    do {
      guard let client = try await hookClient(review, origin: origin) else { return }
      _ = try await client.report(result)
    } catch {
      Self.logger.warning("a hook review's state did not reach its caller", metadata: metadata(review).merging(
        ["state": "\(result.state)", "error": "\(error)"], uniquingKeysWith: { $1 }))
    }
  }

  private func hookCallFailed(_ review: CodeReviewRecord, _ error: String, at time: Int64) async throws {
    Self.logger.warning("a hook review's call to its caller failed", metadata: metadata(review).merging(
      ["error": "\(error)"], uniquingKeysWith: { $1 }))
    try await server.call(.reviewCallFailed, ReviewCallFailed(
      owner: review.owner, review: review.review, call: nil, error: error, at: time), answer: ReviewStepOutcome.self)
  }
}
