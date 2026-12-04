import SwiftUI

/// Interpolates one reveal progress value so a dragged and a released
/// sidebar pass through the same intermediate frames (``SidebarMotion``).
nonisolated struct SidebarLayerMotion: ViewModifier, Animatable {
  enum Layer {
    /// The page, which blurs in place.
    case conversation
    /// The dimming between the page and the sidebar.
    case backdrop
    /// The sidebar, with its own blur, sliding in by `travel`.
    case history(travel: CGFloat)
  }

  /// The page's blur once the sidebar is open.
  static let pageBlur: CGFloat = 30
  /// The sidebar's blur as it starts to appear.
  static let historyBlur: CGFloat = 14

  var progress: CGFloat
  let layer: Layer
  let reduceMotion: Bool

  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }

  @MainActor
  func body(content: Content) -> some View {
    let motion = SidebarMotion(progress: progress)
    switch layer {
    case .conversation:
      content.blur(radius: reduceMotion ? 0 : motion.pageBlur(maximum: Self.pageBlur), opaque: true)
    case .backdrop:
      content.opacity(motion.backdropOpacity)
    case .history(let travel):
      content
        .blur(radius: reduceMotion ? 0 : motion.foregroundBlur(maximum: Self.historyBlur))
        .offset(x: reduceMotion ? 0 : motion.foregroundOffset(travel: travel))
        .opacity(motion.foregroundOpacity)
    }
  }
}
