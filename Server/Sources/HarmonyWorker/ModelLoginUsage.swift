import HarmonyCore

/// Arguments of `harmony-model-login-usage`: what a response said about a
/// login's usage.
public struct ModelLoginUsage: Codable, Sendable, Equatable {
  public var owner: String
  public var login: String
  /// The windows the response's headers reported; nil leaves them as they were.
  public var windows: [LoginUsageWindow]?
  /// Until when the login is out of usage after a limit error; nil leaves
  /// the field as it was.
  public var limited: Int64?
  public var at: Int64

  public init(owner: String, login: String, windows: [LoginUsageWindow]? = nil, limited: Int64? = nil, at: Int64) {
    self.owner = owner
    self.login = login
    self.windows = windows
    self.limited = limited
    self.at = at
  }
}
