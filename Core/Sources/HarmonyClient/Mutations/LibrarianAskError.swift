import Foundation

/// Why `HSR.librarian.ask` got no answer (docs/DATA.md, Asking the
/// librarian).
public enum LibrarianAskError: Error, Sendable, LocalizedError {
  /// The librarian failed, with the reason it gave.
  case failed(String)
  /// No answer came within the time allowed, in seconds.
  case timedOut(Int64)

  public var errorDescription: String? {
    switch self {
    case .failed(let reason): "The librarian could not answer: \(reason)"
    case .timedOut(let seconds): "The librarian did not answer within \(seconds) seconds."
    }
  }
}
