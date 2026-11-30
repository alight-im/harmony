import Foundation

/// The measurements of the sliding sidebar for a window of a given width.
struct SidebarGeometry {
  /// The portion of a phone's width left for the main surface.
  private static let previewFraction: CGFloat = 0.23
  /// The window's width.
  var width: CGFloat
  /// The corner radius of the main surface while the sidebar is open.
  var maxCornerRadius: CGFloat

  /// How much of the main surface stays visible on the right while open.
  var trailingPreviewWidth: CGFloat {
    width * Self.previewFraction
  }

  /// The sidebar's width, capped so a slide-over drawer on an iPad does not
  /// cover the whole window.
  var sidebarReadableWidth: CGFloat {
    min(width - trailingPreviewWidth, 400)
  }

  /// How far the main surface slides to open the sidebar.
  var openOffset: CGFloat {
    sidebarReadableWidth
  }

  func mainSurfaceOffset(progress: CGFloat) -> CGFloat {
    openOffset * progress
  }

  func mainSurfaceCornerRadius(progress: CGFloat) -> CGFloat {
    maxCornerRadius
  }

  func shadowOpacity(progress: CGFloat) -> Double {
    0.06 * progress
  }

  func shadowRadius(progress: CGFloat) -> CGFloat {
    28 * progress
  }
}
