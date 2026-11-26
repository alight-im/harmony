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
  func shouldOpenSidebar(
    translationWidth: CGFloat,
    predictedEndTranslationWidth: CGFloat,
    currentProgress: CGFloat
  ) -> Bool {
    let predicted = currentProgress + (predictedEndTranslationWidth - translationWidth) / max(geometry.openOffset, 1)
    return predicted > openThreshold || currentProgress > 0.5
  }
}
