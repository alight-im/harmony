/// Arguments of `harmony-app-data`.
public struct AppDataQuery: Codable, Sendable, Equatable {
  public var app: String
  public init(app: String) { self.app = app }
}

/// Arguments of `harmony-app-data-save`.
public struct AppDataSave: Codable, Sendable, Equatable {
  public var app: String
  public var key: String
  public var value: Data
  public var at: Int64

  public init(app: String, key: String, value: Data, at: Int64) {
    self.app = app
    self.key = key
    self.value = value
    self.at = at
  }
}

/// Arguments of `harmony-app-data-delete`.
public struct AppDataTarget: Codable, Sendable, Equatable {
  public var app: String
  public var key: String

  public init(app: String, key: String) {
    self.app = app
    self.key = key
  }
}
import Foundation

