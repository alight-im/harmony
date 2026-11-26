/// Arguments of `harmony-account-plan`.
public struct AccountPlanChoice: Codable, Sendable, Equatable {
  /// A built-in plan id or one in `plans`.
  public var plan: String

  public init(plan: String) {
    self.plan = plan
  }
}
