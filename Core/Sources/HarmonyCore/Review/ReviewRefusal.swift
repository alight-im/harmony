import Foundation

/// Why a review, or a step of one, cannot go on: the text a person reads.
public struct ReviewRefusal: Error, Sendable, Equatable, CustomStringConvertible, LocalizedError {
  public var reason: String

  public init(_ reason: String) { self.reason = reason }

  public var description: String { reason }
  public var errorDescription: String? { reason }
}
