import Foundation

/// Why `HSR.librarian.ask` got no answer (docs/DATA.md, Asking the
/// librarian).
public enum LibrarianAskError: Error, Sendable, LocalizedError {
  /// The librarian recorded that it could not answer, with its reason.
  case librarianReported(reason: String)
  /// The librarian recorded that it could not answer, without saying why.
  case noReasonGiven
  /// No answer came within the time allowed, in seconds.
  case timedOut(Int64)

  public var errorDescription: String? {
    switch self {
    case .librarianReported(let reason): "The librarian could not answer: \(reason)"
    case .noReasonGiven: "The librarian could not answer: no reason was given"
    case .timedOut(let seconds): "The librarian did not answer within \(seconds) seconds."
    }
  }
}
