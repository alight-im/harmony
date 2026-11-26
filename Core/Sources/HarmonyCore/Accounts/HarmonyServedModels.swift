import ModelBoard

/// The models Harmony serves every account with its own OpenRouter key
/// (docs/DATA.md, Accounts: Harmony-served models): OpenRouter's free ones.
public enum HarmonyServedModels {
  /// The service Harmony's own key is for.
  public static let service = Service.openRouter

  /// Whether Harmony serves the OpenRouter model `id`: the `:free` models,
  /// whose list prices are all zero.
  public static func serves(_ id: String) -> Bool {
    id.hasSuffix(":free")
  }

  /// Whether a reply on `route` is Harmony-served for an account: the route
  /// is a free OpenRouter model, the server has Harmony's key, and the
  /// account has no OpenRouter login of its own (its own login serves it
  /// otherwise).
  public static func serves(_ route: ModelRoute, keyed: Bool, ownLogins: [ModelLoginRecord]) -> Bool {
    keyed && route.provider == service.rawValue && serves(route.model)
      && !ownLogins.contains { $0.provider == .openRouter }
  }
}
