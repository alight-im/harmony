import Foundation
import HarmonyClient
import HarmonyCore

/// One change to the account's preferences, applied from a view's `.task` so
/// no unstructured task is needed.
struct PreferenceEdit: Hashable {
  /// What to change.
  enum Kind: Hashable {
    case home(ModelRoute?, thinking: String?)
    case toggleFavorite(FavoriteModel)
    case title(ModelRoute?)
    case titleFallback(ModelRoute?)
    case memory(ModelRoute?)
    case profile(String)
    case personality(Personality)

    var isPersonality: Bool {
      if case .personality = self { return true }
      return false
    }
  }

  private let serial = UUID()
  let kind: Kind

  init(_ kind: Kind) { self.kind = kind }

  /// Saves the change.
  @MainActor
  func apply(to preferences: PreferencesModel) async {
    switch kind {
    case .home(let route, let thinking): await preferences.setHome(route, thinking: thinking)
    case .toggleFavorite(let favorite):
      await preferences.toggleFavorite(favorite.route, thinking: favorite.thinking, subtitle: favorite.subtitle)
    case .title(let route): await preferences.update { $0.titleModel = route }
    case .titleFallback(let route): await preferences.update { $0.titleFallbackModel = route }
    case .memory(let route): await preferences.update { $0.memoryModel = route }
    case .profile(let text): await preferences.setProfile(text)
    case .personality(let personality): await preferences.setPersonality(personality)
    }
  }
}
