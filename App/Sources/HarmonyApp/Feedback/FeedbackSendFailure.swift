#if os(iOS)
  import Foundation

  /// Why a feedback report's pictures could not be sent.
  enum FeedbackSendFailure: Error, LocalizedError {
    /// The app is not connected to its file store, so no picture can upload.
    case noFileStore
    /// A picture could not be made into a JPEG.
    case unencodableImage

    var errorDescription: String? {
      switch self {
      case .noFileStore: "the app isn't connected to its file store yet, so the pictures can't upload"
      case .unencodableImage: "a picture couldn't be made into a JPEG"
      }
    }
  }
#endif
