/// What an app sees of a sign-in: ``ModelLoginRequestRecord`` without its
/// secrets.
public struct ModelLoginRequest: Codable, Sendable, Equatable {
  public var request: String
  public var provider: ModelLoginProvider
  public var state: ModelLoginRequestState
  public var url: String?
  public var error: String?
  public var login: String?

  public init(_ record: ModelLoginRequestRecord) {
    request = record.request
    provider = record.provider
    state = record.state
    url = record.url
    error = record.error
    login = record.login
  }
}
