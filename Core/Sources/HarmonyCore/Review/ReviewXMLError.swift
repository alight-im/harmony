import AlightPaperKit
import Foundation

/// Why a model's review could not be read, and where in the `<review>`
/// element (docs/REVIEW.md, The review XML form).
public struct ReviewXMLError: Error, Sendable, Equatable, CustomStringConvertible, LocalizedError {
  public var reason: String
  /// Where in the `<review>` element, counted from its `<`; nil when the
  /// problem has no place.
  public var position: XMLPosition?

  public init(_ reason: String, at position: XMLPosition? = nil) {
    self.reason = reason
    self.position = position
  }

  public var description: String { position.map { "\(reason) (\($0))" } ?? reason }
  public var errorDescription: String? { description }
}
