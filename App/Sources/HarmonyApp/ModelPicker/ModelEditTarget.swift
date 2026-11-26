import HarmonyCore

/// A model whose favorite the detail sheet adds or edits, for `.sheet(item:)`.
struct ModelEditTarget: Identifiable {
  let route: ModelRoute
  let model: CatalogModel
  let existing: FavoriteModel?
  var id: String { "\(route.provider):\(route.model)" }
}
