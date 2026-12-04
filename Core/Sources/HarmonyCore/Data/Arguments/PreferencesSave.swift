/// Arguments of `harmony-preferences-save`: the caller's preferences as they
/// should be.
public struct PreferencesSave: Codable, Sendable, Equatable {
  public var homeModel: ModelRoute?
  public var homeThinking: String?
  public var favorites: [FavoriteModel]
  public var titleModel: ModelRoute?
  public var fallbackModel: ModelRoute?
  public var backgroundModel: ModelRoute?
  public var profile: String
  public var personality: Personality?
  public var at: Int64
  public var loginAffinity: [ModelLoginProvider]?
  /// The account's picture, a file id in its file store; nil keeps the
  /// stored one (an app built before pictures never sends it) and an empty
  /// id removes it.
  public var avatar: String?
  /// Whether to sync a Work folder after an idle turn; nil keeps the stored choice.
  public var autoSyncWorkspaces: Bool?
  /// Omitted by older clients. An empty pins array explicitly clears pins.
  public var navigationLayout: NavigationLayout?
  /// Where a new Work chat works; nil keeps the stored choice.
  public var workPlace: WorkPlaceChoice?
  /// Whether sub-agents get mounts of their own; nil keeps the stored choice.
  public var subagentMounts: Bool?
  /// Whether the sidebar's Pinned group is folded; nil keeps the stored choice.
  public var pinnedFolded: Bool?

  public init(
    homeModel: ModelRoute? = nil,
    homeThinking: String? = nil,
    favorites: [FavoriteModel] = [],
    titleModel: ModelRoute? = nil,
    fallbackModel: ModelRoute? = nil,
    backgroundModel: ModelRoute? = nil,
    profile: String = "",
    personality: Personality? = nil,
    at: Int64,
    loginAffinity: [ModelLoginProvider]? = nil,
    avatar: String? = nil,
    autoSyncWorkspaces: Bool? = nil,
    navigationLayout: NavigationLayout? = nil,
    workPlace: WorkPlaceChoice? = nil,
    subagentMounts: Bool? = nil,
    pinnedFolded: Bool? = nil
  ) {
    self.homeModel = homeModel
    self.homeThinking = homeThinking
    self.favorites = favorites
    self.titleModel = titleModel
    self.fallbackModel = fallbackModel
    self.backgroundModel = backgroundModel
    self.profile = profile
    self.personality = personality
    self.at = at
    self.loginAffinity = loginAffinity
    self.avatar = avatar
    self.autoSyncWorkspaces = autoSyncWorkspaces
    self.navigationLayout = navigationLayout
    self.workPlace = workPlace
    self.subagentMounts = subagentMounts
    self.pinnedFolded = pinnedFolded
  }

  /// A save of `record` as it is, at `at`: the starting point for changing
  /// some of it.
  public init(keeping record: PreferencesRecord, at: Int64) {
    self.init(
      homeModel: record.homeModel, homeThinking: record.homeThinking, favorites: record.favorites,
      titleModel: record.titleModel, fallbackModel: record.fallbackModel, backgroundModel: record.backgroundModel,
      profile: record.profile, personality: record.personality, at: at, loginAffinity: record.loginAffinity,
      avatar: record.avatar, autoSyncWorkspaces: record.autoSyncWorkspaces,
      workPlace: record.workPlace, subagentMounts: record.subagentMounts,
      pinnedFolded: record.pinnedFolded)
  }
}
