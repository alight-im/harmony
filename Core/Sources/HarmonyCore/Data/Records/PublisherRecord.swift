/// Who publishes Apps, and the name people read for them (docs/DATA.md,
/// Publishers). An App's package names only its publisher's id; the name
/// lives here, once, so a publisher renames itself without republishing
/// any App.
public struct PublisherRecord: Codable, Sendable, Equatable {
  /// The id App packages name: `harmony`.
  public var publisher: String
  /// The name shown on every App it publishes: "By Harmony".
  public var name: String
  /// The accounts that may rename it, besides the server's owner.
  public var members: [String]
  public var updated: Int64

  public init(publisher: String, name: String, members: [String] = [], updated: Int64) {
    self.publisher = publisher
    self.name = name
    self.members = members
    self.updated = updated
  }

  /// The publisher of Harmony's own Apps.
  public static let harmony = "harmony"
}
