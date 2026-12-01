import Foundation

/// Decides where a finished sidebar drag settles.
struct SidebarGestureController {
  /// Progress past which a released drag opens the sidebar.
  let openThreshold: CGFloat = 0.42
  /// Progress below which a drag counts as closing.
  let closeThreshold: CGFloat = 0.30
  let geometry: SidebarGeometry

  /// Whether a drag that ended should leave the sidebar open, from where it
  /// was released and where its velocity was carrying it.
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
    let predicted = currentProgress + (predictedEndTranslationWidth - translationWidth) / max(geometry.openOffset, 1)
    return startedOpen ? predicted > 0.75 : predicted > 0.25
  }
}
