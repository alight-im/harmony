/// Which + menu the composer shows on iOS, a developer setting
/// (Settings > Developer > Tools).
enum AddMenuStyle {
  /// The `@AppStorage` key: true shows iOS's own menu instead of Harmony's
  /// card, the default, which expands into the inline camera and photos.
  static let nativeKey = "developer.nativeAddMenu"
}
