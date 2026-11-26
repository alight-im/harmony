/// Arguments of `harmony-account-entitlement`.
public struct AccountEntitlementChange: Codable, Sendable, Equatable {
  /// Whether an entitlement follows the plan or is forced on or off.
  public enum Setting: String, Codable, Sendable, CaseIterable, Identifiable {
    case plan
    case on
    case off

    public var id: String { rawValue }
  }

  /// The entitlement's full name.
  public var entitlement: String
  public var setting: Setting

  public init(entitlement: String, setting: Setting) {
    self.entitlement = entitlement
    self.setting = setting
  }
}
