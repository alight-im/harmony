/// One row of the `model_logins` table: a subscription login or API key an
/// account linked (docs/DATA.md, Model logins).
///
/// It holds credentials, so no query answers it whole; `harmony-model-logins`
/// answers ``ModelLogin`` without them.
public struct ModelLoginRecord: Codable, Sendable, Equatable {
  public var owner: String
  public var login: String
  public var provider: ModelLoginProvider
  /// The provider address or a user label, to tell logins apart.
  public var email: String
  /// Rotation order, lowest first.
  public var order: Int64
  public var access: String
  /// The newest refresh token; providers rotate it on every refresh.
  public var refresh: String
  /// When `access` expires, in milliseconds since 1970.
  public var expires: Int64
  /// The client id OpenAI issued this login's registration; nil for Claude and NIM.
  public var client: String?
  /// OpenAI's last ID token, the `id_token_hint` of a later sign-in.
  public var idToken: String?
  public var windows: [LoginUsageWindow]?
  /// Until when, in milliseconds since 1970, the login is out of usage after
  /// a limit error; nil when it is not.
  public var limited: Int64?
  public var quotaUpdated: Int64?
  /// The model ids the login's provider listed for it at the last successful
  /// list; nil before the first (docs/DATA.md, Model logins, served models).
  public var served: [String]?
  /// When `served` was listed, in milliseconds since 1970.
  public var servedUpdated: Int64?
  public var created: Int64
  public var updated: Int64

  public init(
    owner: String, login: String, provider: ModelLoginProvider, email: String, order: Int64,
    access: String, refresh: String, expires: Int64, client: String? = nil, idToken: String? = nil,
    windows: [LoginUsageWindow]? = nil, limited: Int64? = nil, quotaUpdated: Int64? = nil,
    served: [String]? = nil, servedUpdated: Int64? = nil, created: Int64, updated: Int64
  ) {
    self.served = served
    self.servedUpdated = servedUpdated
    self.owner = owner
    self.login = login
    self.provider = provider
    self.email = email
    self.order = order
    self.access = access
    self.refresh = refresh
    self.expires = expires
    self.client = client
    self.idToken = idToken
    self.windows = windows
    self.limited = limited
    self.quotaUpdated = quotaUpdated
    self.created = created
    self.updated = updated
  }

  /// Whether the login cannot serve a request at `now`: a limit error's
  /// wait has not passed, or a window is full before its reset.
  public func isOutOfUsage(at now: Int64) -> Bool {
    if let limited, limited > now { return true }
    return (windows ?? []).contains { $0.used >= 100 && ($0.resets ?? .max) > now }
  }

  /// When the login has usage again, if it is out at `now`.
  public func usageReturns(after now: Int64) -> Int64? {
    let waits =
      [limited].compactMap { $0 } + (windows ?? []).filter { $0.used >= 100 }.compactMap(\.resets)
    return waits.filter { $0 > now }.max()
  }
}
