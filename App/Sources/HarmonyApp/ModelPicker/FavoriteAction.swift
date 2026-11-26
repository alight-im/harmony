import HarmonyClient
import HarmonyCore
import SwiftUI

/// A change to the account's favorite models.
///
/// A view cannot await it and then be dismissed, so it hands the action to
/// ``EnvironmentValues/submitFavorite``; ``ModelPickerChip`` runs it from its
/// own `.task(id:)`, which outlives the picker sheets.
struct FavoriteAction: Hashable {
  /// What to change.
  enum Kind: Hashable {
    /// Adds the favorite for `route`, or replaces the one it already has.
    case save(ModelRoute, thinking: String?, subtitle: String?)
    /// Removes the favorite for `route`.
    case remove(ModelRoute)
  }

  private let serial = UUID()
  let kind: Kind

  init(_ kind: Kind) { self.kind = kind }

  /// Saves the change.
  @MainActor
  func apply(to preferences: PreferencesModel) async {
    switch kind {
    case .save(let route, let thinking, let subtitle):
      await preferences.update { save in
        let favorite = FavoriteModel(route: route, thinking: thinking, subtitle: subtitle)
        if let index = save.favorites.firstIndex(where: { $0.route.v2 == route.v2 }) {
          save.favorites[index] = favorite
        } else {
          save.favorites.append(favorite)
        }
      }
    case .remove(let route):
      await preferences.update { $0.favorites.removeAll { $0.route.v2 == route.v2 } }
    }
  }
}

/// Hands a favorite change to whoever saves it, called like a function
/// (`submitFavorite(action)`), the way SwiftUI's own `DismissAction` is.
struct SubmitFavoriteAction {
  private let handler: @MainActor (FavoriteAction) -> Void

  /// Wraps `handler`, which receives each change.
  init(_ handler: @escaping @MainActor (FavoriteAction) -> Void) { self.handler = handler }

  /// Submits `action`.
  @MainActor func callAsFunction(_ action: FavoriteAction) { handler(action) }
}

extension EnvironmentValues {
  /// Hands a favorite change to the model picker chip, which saves it.
  @Entry var submitFavorite = SubmitFavoriteAction { _ in }
}
