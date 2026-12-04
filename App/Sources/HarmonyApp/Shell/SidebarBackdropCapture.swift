#if os(iOS)
  import Logging
  import SwiftUI
  import UIKit

  /// The page is frozen for a sidebar gesture. Sample its own window once,
  /// before presenting the overlay, so native tab, scroll and glass views
  /// contribute their actual colors without a second material's gray tint.
  @MainActor
  @Observable
  final class SidebarBackdropCapture {
    @ObservationIgnored weak var host: UIView?
    private static let logger = Logger(label: "harmony.sidebar")
    private var pixels: CGImage?
    private(set) var prepared: SidebarBlurPyramid?
    private(set) var appearance: ColorScheme = .light

    var imageID: ObjectIdentifier? { pixels.map(ObjectIdentifier.init) }

    func clear() {
      pixels = nil
      prepared = nil
    }

    func capture(appearance: ColorScheme) {
      clear()
      self.appearance = appearance
      pixels = snapshot()
    }

    /// Keep the processed image with the presentation, even if iOS detaches
    /// the sidebar's hosting controller while the scene is inactive.
    func prepare() async {
      guard let pixels, prepared == nil else { return }
      do {
        let result = try await SidebarBlurPyramid.prepare(pixels)
        try Task.checkCancellation()
        guard pixels === self.pixels else { return }
        prepared = result
      } catch is CancellationError {
        Self.logger.debug("Sidebar backdrop preparation cancelled")
      } catch {
        Self.logger.error("Preparing sidebar blur failed: \(error); blurring the live page")
        if pixels === self.pixels { clear() }
      }
    }

    private func snapshot() -> CGImage? {
      guard let window = host?.window, !window.bounds.isEmpty,
        window.windowScene?.activationState == .foregroundActive,
        window.rootViewController?.presentedViewController == nil
      else { return nil }

      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.opaque = true
      let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
      var drawn = false
      let page = renderer.image { _ in
        drawn = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
      }
      guard drawn, let pixels = page.cgImage else {
        Self.logger.warning("Could not capture the sidebar backdrop; blurring the live page")
        return nil
      }
      return pixels
    }
  }
#endif
