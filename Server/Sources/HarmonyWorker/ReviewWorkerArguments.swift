import Foundation
import HarmonyCore

/// The adapter call a code review sends (`harmony-review-call-start`).
struct ReviewCallStart: Codable, Sendable {
  var owner: String
  var review: String
  /// The state the review must still be in.
  var state: CodeReviewRecord.State
  /// The new `tunnel_calls` id.
  var call: String
  var device: String
  /// The Work folder's path on that computer.
  var folder: String
  /// The HSR host request for the adapter's plugin.
  var request: Data
  var at: Int64
}

/// A code review's adapter call that failed (`harmony-review-call-failed`).
struct ReviewCallFailed: Codable, Sendable {
  var owner: String
  var review: String
  /// The adapter call that failed; nil for a hook review's call to its caller.
  var call: String?
  var error: String
  var at: Int64
}

/// Why a code review waits, or nil to clear it (`harmony-review-wait`).
struct ReviewWait: Codable, Sendable {
  var owner: String
  var review: String
  var waiting: String?
  var at: Int64
}

/// The ids one new review session is made with, so a repeated call finds
/// its own rows.
struct ReviewSessionStart: Codable, Sendable {
  var session: ReviewSession
  var title: String
  var command: String
  var message: String
  var text: String
  var thinking: String?
}

/// A requested review's snapshot and its reviewer sessions
/// (`harmony-review-snapshot`).
struct ReviewSnapshotStore: Codable, Sendable {
  var owner: String
  var review: String
  /// The adapter call that answered; nil when a hook review's caller did.
  var call: String?
  var snapshot: ChangeSnapshot
  /// The Work folder's path, every session's folder.
  var folder: String
  var sessions: [ReviewSessionStart]
  var at: Int64
}

/// The reviewers' reports and the final review session (`harmony-review-judge`).
struct ReviewJudgeStart: Codable, Sendable {
  var owner: String
  var review: String
  var reports: [ReviewerReport]
  var folder: String
  var judge: ReviewSessionStart
  var at: Int64
}

/// The final review's unreadable answer, sent back once
/// (`harmony-review-judge-again`).
struct ReviewJudgeAgain: Codable, Sendable {
  var owner: String
  var review: String
  var command: String
  var message: String
  var text: String
  var at: Int64
}

/// A review's decision (`harmony-review-decide`).
struct ReviewDecide: Codable, Sendable {
  var owner: String
  var review: String
  var decision: ReviewDecision
  var at: Int64
}

/// What the adapter did with the decision (`harmony-review-published`).
struct ReviewPublishedStore: Codable, Sendable {
  var owner: String
  var review: String
  /// The adapter call that published; nil when a hook review's caller took it.
  var call: String?
  var publication: ReviewPublication
  var at: Int64
}

/// A review that cannot go on (`harmony-review-fail`).
struct ReviewFail: Codable, Sendable {
  var owner: String
  var review: String
  var failure: String
  var at: Int64
}

/// What a step mutation did.
enum ReviewStepOutcome: String, Codable, Sendable {
  /// The step happened.
  case done
  /// The review was not in the state the step needs: another instance
  /// took it, or the person ended it; nothing changed.
  case unchanged
}
