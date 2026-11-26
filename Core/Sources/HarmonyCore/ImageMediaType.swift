import Foundation

/// An image's media type as its bytes show it, whatever its file name or the
/// type it was saved under says.
///
/// Providers check an image's bytes against the media type it is sent with
/// and refuse a mismatch, such as a PNG screenshot labelled `image/jpeg`.
public enum ImageMediaType {
  /// The media type of the image in `data` (`image/png`, `image/jpeg`,
  /// `image/gif` or `image/webp`), or nil when its bytes are none of these.
  public static func detect(in data: Data) -> String? {
    let head = [UInt8](data.prefix(12))
    if head.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return "image/png" }
    if head.starts(with: [0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
    if head.starts(with: Array("GIF87a".utf8)) || head.starts(with: Array("GIF89a".utf8)) { return "image/gif" }
    if head.count == 12, head.starts(with: Array("RIFF".utf8)), Array(head[8..<12]) == Array("WEBP".utf8) {
      return "image/webp"
    }
    return nil
  }
}
