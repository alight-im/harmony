/// A favorite model and the thinking level it is used with.
public struct FavoriteModel: Codable, Sendable, Hashable {
  public var route: ModelRoute
  public var thinking: String?
  /// A short note shown under the model's name.
  public var subtitle: String?

  public init(route: ModelRoute, thinking: String? = nil, subtitle: String? = nil) {
    self.route = route
    self.thinking = thinking
    self.subtitle = subtitle
  }
}

/// One row of the `preferences` table: an account's settings that follow it
/// across devices. Device-only settings (theme, density) stay on the device.
public struct PreferencesRecord: Codable, Sendable, Equatable {
  public var owner: String
  public var homeModel: ModelRoute?
  public var homeThinking: String?
  public var favorites: [FavoriteModel]
  public var titleModel: ModelRoute?
  public var titleFallbackModel: ModelRoute?
  public var memoryModel: ModelRoute?
  /// What the user wrote about themselves for the assistant to know.
  public var profile: String
  /// The voice Harmony speaks in; nil means `Personality.standard`
  /// (docs/DATA.md, Personality).
  public var personality: Personality?
  public var updated: Int64
  /// The providers whose conversations stay on the login they started on;
  /// nil leaves each provider's default (Model logins).
  public var loginAffinity: [ModelLoginProvider]?

  /// Whether `provider`'s conversations stay on the login they started on.
  public func keepsConversations(on provider: ModelLoginProvider) -> Bool {
    loginAffinity.map { $0.contains(provider) } ?? provider.keepsConversationsByDefault
  }

  public init(
    owner: String,
    homeModel: ModelRoute? = nil,
    homeThinking: String? = nil,
    favorites: [FavoriteModel] = [],
    titleModel: ModelRoute? = nil,
    titleFallbackModel: ModelRoute? = nil,
    memoryModel: ModelRoute? = nil,
    profile: String = "",
    personality: Personality? = nil,
    updated: Int64 = 0,
    loginAffinity: [ModelLoginProvider]? = nil
  ) {
    self.owner = owner
    self.homeModel = homeModel
    self.homeThinking = homeThinking
    self.favorites = favorites
    self.titleModel = titleModel
    self.titleFallbackModel = titleFallbackModel
    self.memoryModel = memoryModel
    self.profile = profile
    self.personality = personality
    self.updated = updated
    self.loginAffinity = loginAffinity
  }
}
