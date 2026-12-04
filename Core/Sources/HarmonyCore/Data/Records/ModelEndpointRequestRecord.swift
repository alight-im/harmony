/// A custom endpoint being checked, one row of `model_endpoint_requests`. It
/// syncs to the account's devices and holds no key.
public struct ModelEndpointRequestRecord: Codable, Sendable, Equatable {
  public var owner: String
  public var request: String
  public var name: String
  public var address: String
  public var device: String
  public var contextSize: Int64?
  /// `starting` until the server takes it, `exchanging` while it is checked,
  /// then `linked` or `failed`.
  public var state: ModelLoginRequestState
  public var error: String?
  /// The endpoint it made.
  public var endpoint: String?
  public var created: Int64

  public init(
    owner: String, request: String, name: String, address: String, device: String, contextSize: Int64? = nil,
    state: ModelLoginRequestState = .starting, error: String? = nil, endpoint: String? = nil, created: Int64
  ) {
    self.owner = owner
    self.request = request
    self.name = name
    self.address = address
    self.device = device
    self.contextSize = contextSize
    self.state = state
    self.error = error
    self.endpoint = endpoint
    self.created = created
  }
}
