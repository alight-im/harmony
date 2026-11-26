/// One model a provider offers.
public struct CatalogModel: Codable, Sendable, Equatable, Identifiable {
  public var model: String
  public var displayName: String
  /// A grouping shown in the picker, such as a model family.
  public var namespace: String?
  public var iconLight: String?
  public var iconDark: String?
  /// The reasoning efforts the model accepts, in the provider's order.
  public var reasoningEfforts: [String]

  public var id: String { model }

  public init(model: String, displayName: String, namespace: String? = nil, iconLight: String? = nil, iconDark: String? = nil, reasoningEfforts: [String] = []) {
    self.model = model
    self.displayName = displayName
    self.namespace = namespace
    self.iconLight = iconLight
    self.iconDark = iconDark
    self.reasoningEfforts = reasoningEfforts
  }
}

/// One row of the `providers` table, published by the server.
public struct ProviderRecord: Codable, Sendable, Equatable, Identifiable {
  public var provider: String
  public var name: String
  /// False when the server has no working credentials for it.
  public var available: Bool
  public var models: [CatalogModel]
  /// True when the server serves this provider's free models to every
  /// account with Harmony's own key (Accounts: Harmony-served models); nil
  /// otherwise.
  public var harmonyServes: Bool?

  public var id: String { provider }

  public init(provider: String, name: String, available: Bool, models: [CatalogModel], harmonyServes: Bool? = nil) {
    self.provider = provider
    self.name = name
    self.available = available
    self.models = models
    self.harmonyServes = harmonyServes
  }
}
