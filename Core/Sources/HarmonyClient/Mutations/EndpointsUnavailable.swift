import Foundation

/// The server is older than custom endpoints.
public struct EndpointsUnavailable: LocalizedError, Sendable, Equatable {
  public init() {}

  public var errorDescription: String? {
    "This Harmony server can't add custom endpoints yet. Try again after it is updated."
  }
}
