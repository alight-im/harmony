import Foundation

/// Why Harmony refused a page's XML (docs/PAGES.md, The XML form).
public struct PageXMLError: Error, Sendable, Equatable, CustomStringConvertible, LocalizedError {
  /// What is wrong.
  public var reason: String
  /// Where in the document, when the error has a place.
  public var position: XMLPosition?

  public init(_ reason: String, at position: XMLPosition? = nil) {
    self.reason = reason
    self.position = position
  }

  public var description: String {
    guard let position else { return "The page XML is not valid: \(reason)." }
    return "The page XML is not valid at \(position): \(reason)."
  }

  public var errorDescription: String? { description }
}
