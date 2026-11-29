// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRACS` module's
// interface from it, and the App's plugin shares its types.

/// One worker invocation from the durable invocation ledger.
public struct HSRACSInvocation: Codable, Sendable, Equatable {
  /// The invocation id.
  public var id: String
  /// The function it ran.
  public var function: String
  /// The version it ran.
  public var version: Int?
  /// `queued`, `running`, `completed` or `failed`.
  public var state: String?
  /// The payload it was given.
  public var payload: String?
  /// What the function answered, once completed.
  public var result: String?
  /// Why it failed, when it did.
  public var error: String?
  /// When it was queued (ISO 8601).
  public var startedAt: String?
  /// When it finished (ISO 8601).
  public var finishedAt: String?

  /// A Invocation from its parts.
  public init(
    id: String, function: String, version: Int? = nil, state: String? = nil, payload: String? =
    nil, result: String? = nil, error: String? = nil, startedAt: String? = nil, finishedAt:
    String? = nil
  ) {
    self.id = id
    self.function = function
    self.version = version
    self.state = state
    self.payload = payload
    self.result = result
    self.error = error
    self.startedAt = startedAt
    self.finishedAt = finishedAt
  }
}
