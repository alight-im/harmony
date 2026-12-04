import Foundation

/// Maps horizontal drag distance to a compact sidebar's reveal progress.
struct SidebarGeometry {
  /// The window's width.
  var width: CGFloat

  /// The travel for a complete reveal. A wider window does not require the
  /// person to drag farther than they would on a phone.
  var openOffset: CGFloat { max(1, min(width, 400)) }
}
