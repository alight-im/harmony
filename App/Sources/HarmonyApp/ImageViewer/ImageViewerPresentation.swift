import HarmonyCore
import HarmonyClient
import SwiftUI

extension View {
  /// Shows `image` in the shared ``ImageViewer`` while it is set, zooming out
  /// of the thumbnail marked with ``SwiftUI/View/imageViewerSource(_:in:)``
  /// in `namespace` and back into it.
  ///
  /// On iOS the viewer is a full-screen cover with SwiftUI's zoom
  /// transition: its own swipe follows the finger back into the thumbnail,
  /// keeping the whole viewer on screen. (A UIKit-presented zoom, tried for
  /// a swipe that may start on a diagonal, blanked and stuttered.) On the
  /// Mac it is a sheet.
  ///
  /// - Parameter findInChat: Opens a conversation by id; given only where
  ///   Find in Chat belongs (the Library).
  func imageViewer(
    _ image: Binding<ViewedImage?>, in namespace: Namespace.ID, findInChat: ((String) -> Void)? = nil
  ) -> some View {
    #if os(iOS)
      fullScreenCover(item: image) { image in
        ImageViewer(image: image, findInChat: findInChat)
          .navigationTransition(.zoom(sourceID: image.id, in: namespace))
      }
    #else
      sheet(item: image) { image in
        ImageViewer(image: image, findInChat: findInChat).frame(minWidth: 640, minHeight: 480)
      }
    #endif
  }

  /// Marks this thumbnail as where the viewer for the image `id` zooms from.
  func imageViewerSource(_ id: String, in namespace: Namespace.ID) -> some View {
    #if os(iOS)
      matchedTransitionSource(id: id, in: namespace)
    #else
      self
    #endif
  }
}
