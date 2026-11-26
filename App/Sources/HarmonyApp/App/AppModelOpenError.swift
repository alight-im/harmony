import Foundation

/// Why the account's local data could not be opened, beyond the error of
/// the step that failed.
enum AppModelOpenError: Error, LocalizedError {
  /// Opening failed, and closing the half-opened replica failed too.
  case closeAfterFailure(opening: String, closing: String)

  var errorDescription: String? {
    switch self {
    case .closeAfterFailure(let opening, let closing):
      "Opening failed (\(opening)), and closing the local data afterwards failed too (\(closing))."
    }
  }
}
