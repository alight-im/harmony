/// Which + menu the composer shows on iOS, a developer setting
/// (Settings > Developer > Tools).
enum AddMenuStyle {
  /// The `@AppStorage` key: true shows Harmony's own card, which expands
  /// into the inline camera and photos, instead of iOS's menu, the default.
  static let cardKey = "developer.cardAddMenu"
}
