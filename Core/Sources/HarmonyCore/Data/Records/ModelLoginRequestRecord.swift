/// One row of the `model_login_requests` table: a sign-in in progress
/// (docs/DATA.md, Model logins).
///
/// The PKCE verifier, state, nonce, code and client stay on the server:
/// `harmony-model-login-request` answers ``ModelLoginRequest``.
public struct ModelLoginRequestRecord: Codable, Sendable, Equatable {
  public var owner: String
  public var request: String
  public var provider: ModelLoginProvider
  /// The app's loopback callback port.
  public var port: Int64
  public var state: ModelLoginRequestState
  public var url: String?
  public var error: String?
  public var login: String?
  public var created: Int64
  public var verifier: String?
  public var oauthState: String?
  public var nonce: String?
  public var code: String?
  /// The callback's `state`, checked against `oauthState`.
  public var returnedState: String?
  public var client: String?
  /// The computer the sign-in is for, which holds the login it makes; nil
  /// for a sign-in from an app that names none.
  public var device: String?

  public init(
    owner: String, request: String, provider: ModelLoginProvider, port: Int64,
    state: ModelLoginRequestState = .starting, url: String? = nil, error: String? = nil,
    login: String? = nil,
    created: Int64, verifier: String? = nil, oauthState: String? = nil, nonce: String? = nil,
    code: String? = nil, returnedState: String? = nil, client: String? = nil, device: String? = nil
  ) {
    self.device = device
    self.owner = owner
    self.request = request
    self.provider = provider
    self.port = port
    self.state = state
    self.url = url
    self.error = error
    self.login = login
    self.created = created
    self.verifier = verifier
    self.oauthState = oauthState
    self.nonce = nonce
    self.code = code
    self.returnedState = returnedState
    self.client = client
  }

  /// The address the browser comes back to.
  public var redirect: String {
    switch provider {
    case .claude: "http://localhost:\(port)/callback"
    case .openai, .nvidiaNIM, .openRouter, .devin: "http://127.0.0.1:\(port)/auth/callback"
    }
  }

  /// The request with its secrets cleared, once nothing more happens to it.
  public func settled(_ state: ModelLoginRequestState, error: String? = nil, login: String? = nil)
    -> Self
  {
    var settled = self
    settled.state = state
    settled.error = error
    settled.login = login
    settled.verifier = nil
    settled.oauthState = nil
    settled.nonce = nil
    settled.code = nil
    settled.returnedState = nil
    settled.client = nil
    return settled
  }
}
