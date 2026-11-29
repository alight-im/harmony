import HarmonyCore
import HarmonyClient
import CoreGraphics
import Foundation

/// An image the shared viewer (``ImageViewer``) shows: a picture stored in
/// the account's file store, or one already on the device (a screenshot).
struct ViewedImage: Identifiable {
  /// Where the picture comes from.
  enum Content {
    /// A file in the account's file store, by id.
    case stored(file: String)
    /// A picture already decoded on the device.
    case picture(CGImage)
  }

  /// Ties the viewer to its thumbnail for the zoom transition: the file id,
  /// or the thumbnail's own id for a picture on the device.
  let id: String
  let content: Content
  /// The name shown in the viewer's title and given to a download.
  let filename: String
  /// The conversation the picture was shared in, for Find in Chat; set only
  /// for pictures opened from the Library.
  var conversation: String?

  /// A picture stored as `file`, named `filename`.
  static func stored(_ file: String, filename: String, conversation: String? = nil) -> ViewedImage {
    ViewedImage(id: file, content: .stored(file: file), filename: filename, conversation: conversation)
  }
}
