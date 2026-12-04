import SwiftUI

/// Interpolates one reveal progress value so a dragged and a released
/// sidebar pass through the same intermediate frames.
nonisolated struct SidebarLayerMotion: ViewModifier, Animatable {
  enum Layer {
    case conversation
    case backdrop
    case history(travel: CGFloat)
  }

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
      content.blur(radius: reduceMotion ? 0 : 6 * motion.overlap)
    case .backdrop:
      content.opacity(motion.backdropOpacity)
    case .history(let travel):
      content
        .blur(radius: reduceMotion ? 0 : 4 * motion.overlap)
        .offset(x: reduceMotion ? 0 : motion.foregroundOffset(travel: travel))
        .opacity(motion.foregroundOpacity)
    }
  }
}
