#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

/// How far an adapter got publishing one review, so a retried publish goes
/// on where the last attempt stopped and writes nothing twice
/// (docs/REVIEW.md, Adapters).
public protocol ReviewPublishLedger: Sendable {
  /// How many of the review's writes are done.
  func completedSteps(of review: String) throws -> Int
  /// Records that `steps` of the review's writes are done.
  func record(_ steps: Int, of review: String) throws
}

/// The ledger in the App's own durable data (`HSR.appData`), keyed
/// `review-published/<review>`.
public struct HSRAppDataPublishLedger: ReviewPublishLedger {
  public init() {}

  public func completedSteps(of review: String) throws -> Int {
    try HSR.appData.read(forKey: Self.key(review), as: Int.self) ?? 0
  }

  public func record(_ steps: Int, of review: String) throws {
    try HSR.appData.save(steps, forKey: Self.key(review))
  }

  private static func key(_ review: String) -> String { "review-published/\(review)" }
}
