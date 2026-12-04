/// One secret of a login or endpoint, one row of `model_secrets`.
///
/// Server-only: no query reads the table and `harmony-rows` refuses it, so no
/// row of it syncs to any device. A query that read it would send its rows
/// to that device, whatever the query answered.
public struct ModelSecretRecord: Codable, Sendable, Equatable {
  /// The secret's names.
  public enum Name {
    /// A custom endpoint's key.
    public static let apiKey = "apiKey"
    /// The key of an endpoint still being checked, under its request's id.
    public static let pendingKey = "pendingKey"
  }

  public var owner: String
  /// The login, endpoint or request the secret belongs to.
  public var holder: String
  public var name: String
  public var value: String

  public init(owner: String, holder: String, name: String, value: String) {
    self.owner = owner
    self.holder = holder
    self.name = name
    self.value = value
  }
}
