/// Arguments of `harmony-preferences-save`: the caller's preferences as they
/// should be.
public struct PreferencesSave: Codable, Sendable, Equatable {
  public var homeModel: ModelRoute?
  public var homeThinking: String?
  public var favorites: [FavoriteModel]
  public var titleModel: ModelRoute?
  public var titleFallbackModel: ModelRoute?
  public var memoryModel: ModelRoute?
  public var profile: String
  public var personality: Personality?
  public var at: Int64
  public var loginAffinity: [ModelLoginProvider]?

  public init(
    homeModel: ModelRoute? = nil,
    homeThinking: String? = nil,
    favorites: [FavoriteModel] = [],
    titleModel: ModelRoute? = nil,
    titleFallbackModel: ModelRoute? = nil,
    memoryModel: ModelRoute? = nil,
    profile: String = "",
    personality: Personality? = nil,
    at: Int64,
    loginAffinity: [ModelLoginProvider]? = nil
  ) {
    self.homeModel = homeModel
    self.homeThinking = homeThinking
    self.favorites = favorites
    self.titleModel = titleModel
    self.titleFallbackModel = titleFallbackModel
    self.memoryModel = memoryModel
    self.profile = profile
    self.personality = personality
    self.at = at
    self.loginAffinity = loginAffinity
  }
}
