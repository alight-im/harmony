import Foundation

/// The visual state shared by the chat, backdrop and sidebar throughout a swipe.
struct SidebarMotion {
  private let progress: CGFloat

  init(progress: CGFloat) {
    self.progress = min(max(progress, 0), 1)
  }

  /// Material reveals the stationary chat gradually during dismissal.
  var backdropOpacity: CGFloat { progress }

  /// Sidebar rows dissolve while the conversation is still visible underneath.
  var foregroundOpacity: CGFloat {
    let fraction = min(max((progress - 0.06) / 0.88, 0), 1)
    return fraction * fraction * (3 - 2 * fraction)
  }

  /// The sidebar moves towards its opening edge as it disappears.
  func foregroundOffset(travel: CGFloat) -> CGFloat { -travel * (1 - progress) }

  /// Both surfaces soften during the overlap. At rest the material handles
  /// backdrop blur and the foreground stops using a filter.
  var overlap: CGFloat { 4 * progress * (1 - progress) }
}
