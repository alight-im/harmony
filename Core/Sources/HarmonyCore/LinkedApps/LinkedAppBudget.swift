/// Whether a linked app may spend more of a person's usage limits
/// (docs/LINKED_APPS.md, Usage).
///
/// A provider reports each limit only as a whole: how much of a window is
/// used. The app's part of that is its share of what Harmony ran in the
/// window, by cost (by tokens where calls carry no cost). The app is refused
/// once its part of any window reaches the share the person allowed.
public struct LinkedAppBudget: Sendable, Equatable {
  /// One usage window of one login, and what ran in it.
  public struct Window: Sendable, Equatable {
    public var name: String
    /// How much of the window is used, 0 to 100.
    public var used: Double
    /// What the app's work weighed in the window, and everything's.
    public var appWeight: Int64
    public var totalWeight: Int64

    public init(name: String, used: Double, appWeight: Int64, totalWeight: Int64) {
      self.name = name
      self.used = used
      self.appWeight = appWeight
      self.totalWeight = totalWeight
    }

    /// The part of the window the app used, 0 to 100.
    public var appUsed: Double {
      guard totalWeight > 0, appWeight > 0 else { return 0 }
      return used * Double(min(appWeight, totalWeight)) / Double(totalWeight)
    }
  }

  /// The share the person allowed, in percent.
  public var share: Int64
  public var windows: [Window]

  public init(share: Int64, windows: [Window]) {
    self.share = share
    self.windows = windows
  }

  /// The window the app has used most of.
  public var fullest: Window? { windows.max { $0.appUsed < $1.appUsed } }

  /// Why the app may not start more work now; nil when it may. A share of 0
  /// refuses everything. A person whose logins report no limit has nothing
  /// to take a share of, so only a share of 0 refuses them.
  public func refusal(app: String) -> String? {
    if share <= 0 { return "usage-limit: \(app) may use none of your limits (Settings, Linked apps, \(app))" }
    guard let fullest, fullest.appUsed >= Double(share) else { return nil }
    return "usage-limit: \(app) has used \(Int(fullest.appUsed.rounded()))% of your \(fullest.name) limit, and may use \(share)%"
  }
}
