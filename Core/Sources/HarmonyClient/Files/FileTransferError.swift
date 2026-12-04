/// Why a ``FileTransfer`` request failed.
public enum FileTransferError: Error, Equatable, CustomStringConvertible {
  /// The id cannot name a file.
  case invalidFile(String)
  /// The server answered with an unexpected HTTP status; 0 when the answer
  /// was not HTTP.
  case status(Int)

  public var description: String {
    switch self {
    case .invalidFile(let file): "not a file id: \(file)"
    case .status(401): "sign in required"
    case .status(404): "the file is not stored"
    case .status(503): "Harmony storage is temporarily unavailable. Try again shortly."
    case .status(413): "the file is larger than 50 MB"
    case .status(let code): "the server answered \(code)"
    }
  }
}
