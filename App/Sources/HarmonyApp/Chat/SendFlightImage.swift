import CoreGraphics
import ImageIO
import Foundation

/// A picture flying with a sent message, from its thumbnail in the composer
/// to its tile in the new message (``SendFlight``).
struct SendFlightImage: Identifiable, Sendable {
  /// The attachment's file id, which its tile in the message shares.
  let id: String
  let image: CGImage
  /// The composer thumbnail's frame, in window coordinates.
  let start: CGRect

  /// The longer side a flying picture is decoded at.
  static let pixels = 360

  /// A small decode of `data` for the flight; nil when it is not a picture.
  static func thumbnail(from data: Data) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: pixels,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }
}
