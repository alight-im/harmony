/// Arguments of `harmony-app-add`, `-enable`, `-current` and `-remove`.
public struct AppChange: Codable, Sendable, Equatable {
  public var app: String
  /// `harmony-app-enable`: whether it is enabled.
  public var enabled: Bool?
  /// `harmony-app-current`: the kept version to make current.
  public var version: String?
  public var at: Int64

  public init(app: String, enabled: Bool? = nil, version: String? = nil, at: Int64) {
    self.app = app
    self.enabled = enabled
    self.version = version
    self.at = at
  }
}
