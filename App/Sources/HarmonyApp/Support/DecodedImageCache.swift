import CoreGraphics

/// Pictures already decoded at a given size, kept in memory so a grid shown
/// again draws at once instead of reading and decoding every file anew.
///
/// Bounded by the decoded bytes; the least recently used pictures go first.
@MainActor
final class DecodedImageCache {
  /// Decoded bytes held at most.
  private let capacity = 32 * 1024 * 1024
  private var images: [Key: CGImage] = [:]
  /// Least recently used first.
  private var order: [Key] = []
  private var bytes = 0

  private struct Key: Hashable {
    let file: String
    let maxPixels: Int
  }

  /// The picture of `file` decoded at `maxPixels`, when one is kept.
  func image(file: String, maxPixels: CGFloat) -> CGImage? {
    let key = Key(file: file, maxPixels: Int(maxPixels))
    guard let image = images[key] else { return nil }
    touch(key)
    return image
  }

  /// Keeps `image` as the picture of `file` decoded at `maxPixels`.
  func insert(_ image: CGImage, file: String, maxPixels: CGFloat) {
    guard Self.cost(image) <= capacity else { return }
    let key = Key(file: file, maxPixels: Int(maxPixels))
    if let old = images.updateValue(image, forKey: key) {
      bytes -= Self.cost(old)
    }
    bytes += Self.cost(image)
    touch(key)
    while bytes > capacity, let oldest = order.first {
      order.removeFirst()
      if let removed = images.removeValue(forKey: oldest) { bytes -= Self.cost(removed) }
    }
  }

  func removeAll() {
    images.removeAll()
    order.removeAll()
    bytes = 0
  }

  private func touch(_ key: Key) {
    order.removeAll { $0 == key }
    order.append(key)
  }

  private static func cost(_ image: CGImage) -> Int { image.bytesPerRow * image.height }
}
