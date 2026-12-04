import Foundation

/// Decides where a finished sidebar drag settles.
struct SidebarGestureController {
  let openThreshold: CGFloat = 0.25
  let geometry: SidebarGeometry

  /// An overlay travels a fraction of the screen, not a full drawer width.
  var travel: CGFloat { SidebarMotion.dragTravel }

  /// Whether a drag that let go at `currentProgress` ends with the sidebar
  /// open. It goes by direction and fling: a drag that started open closes
  /// once the release (with the fling carried on) would take it a quarter of
  /// the way shut, and one that started closed opens a quarter of the way
  /// open, so a short flick is enough either way.
  func shouldOpenSidebar(
    translationWidth: CGFloat,
    predictedEndTranslationWidth: CGFloat,
    currentProgress: CGFloat,
    startedOpen: Bool
  ) -> Bool {
    let predicted = currentProgress + (predictedEndTranslationWidth - translationWidth) / max(travel, 1)
    return startedOpen ? predicted > 1 - openThreshold : predicted > openThreshold
  }
}
