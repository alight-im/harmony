import HarmonyCore

/// Reads a V1 `Route { provider, model }` setting.
enum LegacyRoute {
  /// The route, or nil when there is none or it names no model.
  static func route(_ value: LegacyValue?) -> ModelRoute? {
    guard let value else { return nil }
    let model = value.text("model")
    guard !model.isEmpty else { return nil }
    return ModelRoute(provider: value.text("provider"), model: model)
  }
}
