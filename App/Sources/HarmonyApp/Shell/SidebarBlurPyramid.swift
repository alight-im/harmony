import Accelerate
import CoreGraphics
import Foundation
import SwiftUI

/// Prepared once per frozen page. A wider kernel needs fewer pixels, so
/// each successive blur occupies about a quarter of the previous level.
struct SidebarBlurPyramid {
  struct Level {
    let radius: Double
    let image: Image
  }

  let levels: [Level]

  /// Only the window read needs UIKit. Prepare the frozen pixels while
  /// the main actor tracks the finger and lays out the first frame.
  @concurrent static func prepare(_ pixels: CGImage) async throws -> Self {
    try Task.checkCancellation()
    return try Self(page: pixels)
  }

  init(page: CGImage) throws {
    // Extend the actual background beyond the scaled page, so the blur
    // reaches the edges without a hard inset rectangle as the page shrinks.
    let border = Int(ceil(Double(page.height) * 0.03))
    let width = page.width + 2 * border
    let height = page.height + 2 * border
    guard let padded = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                 bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CocoaError(.coderInvalidValue) }
    padded.draw(page, in: CGRect(x: border, y: border, width: page.width, height: page.height))
    guard var input = padded.makeImage() else { throw CocoaError(.coderInvalidValue) }
    var levels = [Level(radius: 0, image: Image(decorative: input, scale: 1))]
    expansion = CGSize(width: Double(width) / Double(page.width), height: Double(height) / Double(page.height))
    var previous = 0.0
    for radius in [1.414, 2.8, 5.5, 11, 20, 34, 56] {
      try Task.checkCancellation()
      // Three box filters of width n have combined variance (n² - 1) / 4.
      let width: UInt32 = previous == 0 ? 3 : 5
      let variance = Double(width * width - 1) / 4
      let scale = min(1, sqrt(variance / (radius * radius - previous * previous)))
      input = try Self.blur(input, width: max(1, Int((Double(padded.width) * scale).rounded())),
                            height: max(1, Int((Double(padded.height) * scale).rounded())), kernel: width)
      levels.append(Level(radius: radius, image: Image(decorative: input, scale: 1)))
      previous = radius
    }
    self.levels = levels
  }

  let expansion: CGSize

  private static func blur(_ source: CGImage, width: Int, height: Int, kernel: UInt32) throws -> CGImage {
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let data = context.data else { throw CocoaError(.coderInvalidValue) }
    context.interpolationQuality = .medium
    context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
    var pixels = vImage_Buffer(data: data, height: vImagePixelCount(height),
                               width: vImagePixelCount(width), rowBytes: context.bytesPerRow)
    var temp = try vImage_Buffer(width: width, height: height, bitsPerPixel: 32)
    defer { temp.free() }
    for pass in 0..<3 {
      var from = pass == 1 ? temp : pixels
      var to = pass == 1 ? pixels : temp
      let error = vImageBoxConvolve_ARGB8888(
        &from, &to, nil, 0, 0, kernel, kernel, nil, vImage_Flags(kvImageEdgeExtend))
      guard error == kvImageNoError else { throw vImage.Error(vImageError: error) }
    }
    let error = vImageCopyBuffer(&temp, &pixels, 4, vImage_Flags(kvImageNoFlags))
    guard error == kvImageNoError else { throw vImage.Error(vImageError: error) }
    guard let result = context.makeImage() else { throw CocoaError(.coderInvalidValue) }
    return result
  }
}
