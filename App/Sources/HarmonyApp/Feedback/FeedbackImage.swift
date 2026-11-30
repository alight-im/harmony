#if os(iOS)
  import UIKit

  /// One picture a feedback report carries: the screenshot taken as the
  /// device was shaken, or an image the person added from Photos.
  struct FeedbackImage: Identifiable {
    /// The screenshot's id, fixed so it keeps its place and its viewer
    /// transition when it is left out and added back.
    static let screenshotID = "feedback-screenshot"

    let id: String
    let image: UIImage
  }
#endif
