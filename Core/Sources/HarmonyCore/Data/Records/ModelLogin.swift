/// What an app sees of a linked login: ``ModelLoginRecord`` without its
/// tokens.
public struct ModelLogin: Codable, Sendable, Equatable, Identifiable {
  public var login: String
  public var provider: ModelLoginProvider
  /// The provider address or key label shown to tell logins apart.
  public var email: String
  public var order: Int64
  public var windows: [LoginUsageWindow]?
  public var limited: Int64?
  public var quotaUpdated: Int64?
  public var created: Int64
  /// The computer that holds the login (``ModelLoginRecord/holder``).
  public var holder: String?

  public var id: String { login }

  public init(_ record: ModelLoginRecord) {
    login = record.login
    provider = record.provider
    email = record.email
    order = record.order
    windows = record.windows
    limited = record.provider == .claude ? nil : record.limited
    quotaUpdated = record.quotaUpdated
    created = record.created
    holder = record.holder
  }
}
