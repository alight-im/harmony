import Foundation
import KwiftDB

/// One app-owned durable value in the signed-in person's KwiftDB database.
public struct AppDataRecord: Codable, Sendable, Equatable, Identifiable {
  /// The account that owns this value.
  public var owner: String
  /// The stable app id from the app manifest.
  public var app: String
  /// The app's key within its namespace.
  public var dataKey: String
  /// Kten-encoded app data; the host does not interpret its contents.
  public var value: Data
  public var updated: Int64

  public var id: String { "\(app):\(dataKey)" }

  /// The maximum bytes in one app data value.
  public static let maximumValueBytes = 16 * 1024 * 1024

  public init(owner: String, app: String, key: String, value: Data, updated: Int64) {
    self.owner = owner
    self.app = app
    self.dataKey = key
    self.value = value
    self.updated = updated
  }

  private enum CodingKeys: String, CodingKey {
    case owner
    case app
    case dataKey = "key"
    case value
    case updated
  }
}
