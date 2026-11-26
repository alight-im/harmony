#if canImport(KCoreGraphics)
import KCoreGraphics
#else
import CoreGraphics
#endif
import Foundation
#if canImport(KImageIO)
import KImageIO
#else
import ImageIO
#endif

/// Decodes attachment pictures off the main actor, scaled down to what a
/// view shows, so a 12-megapixel photo never decodes whole on the main thread.
enum AttachmentImageDecoder {
  /// A picture of `data` whose longer side is at most `maxPixels`, or nil
  /// when the bytes are not a picture.
  @concurrent
  static func image(from data: Data, maxPixels: CGFloat) async -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: max(1, Int(maxPixels)),
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }

  /// `data` as a JPEG whose longer side is at most `maxPixels`, for sending
  /// a photo: models take JPEG, and a smaller file uploads faster. Nil when
  /// the bytes are not a picture.
  @concurrent
  static func jpeg(from data: Data, maxPixels: CGFloat, quality: CGFloat = 0.85) async -> Data? {
    guard let image = await image(from: data, maxPixels: maxPixels) else { return nil }
    let output = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil) else {
      return nil
    }
    CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return output as Data
  }
}
