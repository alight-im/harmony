#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

/// A version control system's code review adapter: what an App's HSR plugin
/// adopts to translate between its system and Harmony's model of changes
/// and reviews (docs/REVIEW.md, Adapters). It translates; Harmony decides.
public protocol HSRVersionControlAdapter: Sendable {
  /// The change's latest revision, whole.
  func snapshot(of change: HSRChangeReference) throws -> HSRChangeSnapshot
  /// Writes `publishing`'s decision into the system, or answers
  /// `superseded` when the change moved past the reviewed revision. Safe to
  /// run twice for one review.
  func publish(_ publishing: HSRReviewPublishing) throws -> HSRReviewPublication
}

/// Answers Harmony's adapter operations, `vcs.snapshot` and `vcs.publish`,
/// with an ``HSRVersionControlAdapter``; any other operation goes to
/// `otherwise`, the App's own operations.
public enum HSRVersionControlPlugin {
  /// The operations Harmony calls on an adapter.
  public static let operations: Set<String> = ["vcs.snapshot", "vcs.publish"]

  /// Registers the plugin's handler: the adapter's operations, then the
  /// App's own.
  public static func run(
    _ adapter: some HSRVersionControlAdapter,
    otherwise: @escaping @Sendable (HSRAppPluginRequest) throws -> Data
  ) {
    HarmonyHSRPlugin.run { request in
      try answer(request, with: adapter) ?? otherwise(request)
    }
  }

  /// The answer to `request` when it is an adapter operation; nil otherwise.
  public static func answer(_ request: HSRAppPluginRequest, with adapter: some HSRVersionControlAdapter) throws -> Data? {
    switch request.operation {
    case "vcs.snapshot":
      let change = try HSRWire.decode(HSRChangeReference.self, from: request.payload)
      return try HSRWire.encode(try adapter.snapshot(of: change))
    case "vcs.publish":
      let publishing = try HSRWire.decode(HSRReviewPublishing.self, from: request.payload)
      return try HSRWire.encode(try adapter.publish(publishing))
    default:
      return nil
    }
  }
}
