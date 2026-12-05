import Foundation

/// An image's media type as its bytes show it, whatever its file name or the
/// type it was saved under says.
///
/// Providers check an image's bytes against the media type it is sent with
/// and refuse a mismatch, such as a PNG screenshot labelled `image/jpeg`.
public enum ImageMediaType {
  /// Limit each attachment before a long conversation reaches Claude's
  /// tighter limit. An existing image at the limit is left byte-for-byte intact.
  public static func needsScaling(_ data: Data) -> Bool {
    guard let extent = dimensions(data) else { return false }
    return max(extent.width, extent.height) > 3_000
  }

  /// Read only the headers. JPEG may have metadata before its first frame.
  private static func dimensions(_ data: Data) -> (width: Int, height: Int)? {
    func byte(_ index: Int) -> Int { Int(data[data.startIndex + index]) }
    func big(_ index: Int) -> Int { byte(index) << 8 | byte(index + 1) }
    func little(_ index: Int) -> Int { byte(index + 1) << 8 | byte(index) }
    switch detect(in: data) {
    case "image/png" where data.count >= 24:
      guard big(12) == 0x4948, big(14) == 0x4452 else { return nil }
      return (big(16) << 16 | big(18), big(20) << 16 | big(22))
    case "image/gif" where data.count >= 10:
      return (little(6), little(8))
    case "image/webp" where data.count >= 25:
      switch String(decoding: data.dropFirst(12).prefix(4), as: UTF8.self) {
      case "VP8X" where data.count >= 30:
        return (1 + (little(24) | byte(26) << 16), 1 + (little(27) | byte(29) << 16))
      case "VP8 " where data.count >= 30:
        return (little(26) & 0x3FFF, little(28) & 0x3FFF)
      case "VP8L" where byte(20) == 0x2F:
        return (1 + (little(21) & 0x3FFF), 1 + ((little(22) >> 6 | byte(24) << 10) & 0x3FFF))
      default: return nil
      }
    case "image/jpeg":
      var start = 2
      while start < data.count && byte(start) == 0xFF {
        repeat { start += 1 } while start < data.count && byte(start) == 0xFF
        guard start < data.count else { return nil }
        let marker = byte(start)
        start += 1
        switch marker {
        case 0xDA, 0xD9, 0: return nil
        case 0x01, 0xD0...0xD8: continue
        default: break
        }
        guard data.count - start >= 2 else { return nil }
        let length = big(start)
        guard length >= 2, length <= data.count - start else { return nil }
        switch marker {
        case 0xC0...0xC3, 0xC5...0xC7, 0xC9...0xCB, 0xCD...0xCF:
          guard length >= 8 else { return nil }
          return (big(start + 5), big(start + 3))
        default: start += length
        }
      }
      return nil
    default: return nil
    }
  }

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
