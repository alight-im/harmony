import Foundation

/// Why an `HSR.librarian` operation could not be done.
enum LibrarianOperationError: Error, Sendable, LocalizedError {
  case unsupported(String)

  var errorDescription: String? {
    switch self {
    case .unsupported(let operation): "HSR.librarian has no operation \(operation)."
    }
  }
}
