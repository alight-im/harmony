import Foundation

/// The visual state of the page, its dimming and the sidebar at one reveal
/// progress, shared by a swipe and a released animation.
///
/// The page and the sidebar blur separately. The page stays where it is and
/// leads: it blurs and dims first and stays blurred while the sidebar is
/// open. The sidebar follows: it has its own blur, which clears as it fades
/// in and slides in from its opening edge, so it comes into focus over a
/// page that has already gone soft.
struct SidebarMotion {
  private let progress: CGFloat

  init(progress: CGFloat) {
    self.progress = min(max(progress, 0), 1)
  }

  /// How far the page has gone out of focus: fast at first, so the page is
  /// soft before the sidebar is readable.
  var pageFraction: CGFloat { 1 - (1 - progress) * (1 - progress) }

  /// The page's blur, out of `maximum`, which it keeps while the sidebar is
  /// open.
  func pageBlur(maximum: CGFloat) -> CGFloat { maximum * pageFraction }

  /// The dimming over the blurred page.
  var backdropOpacity: CGFloat { pageFraction }

  /// How far the sidebar has come into focus. It starts once the page has
  /// begun to soften, and eases in and out.
  private var foregroundFraction: CGFloat {
    let fraction = min(max((progress - 0.12) / 0.88, 0), 1)
    return fraction * fraction * (3 - 2 * fraction)
  }

  /// The sidebar's opacity.
  var foregroundOpacity: CGFloat { foregroundFraction }

  /// The sidebar's own blur, out of `maximum`: none once it is open.
  func foregroundBlur(maximum: CGFloat) -> CGFloat { maximum * (1 - foregroundFraction) }

  /// The sidebar's offset from where it rests, towards its opening edge.
  func foregroundOffset(travel: CGFloat) -> CGFloat { -travel * (1 - pageFraction) }
}
