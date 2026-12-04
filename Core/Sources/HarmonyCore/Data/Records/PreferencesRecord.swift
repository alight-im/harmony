/// Ordered More destinations and pinned tabs for one Harmony account.
public struct NavigationLayout: Codable, Equatable, Sendable {
  public var order: [String]
  public var pins: [String]

  public init(order: [String], pins: [String]) {
    self.order = order
    self.pins = pins
  }
}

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
  public var fallbackModel: ModelRoute?
  public var backgroundModel: ModelRoute?
  /// What the user wrote about themselves for the assistant to know.
  public var profile: String
  /// The voice Harmony speaks in; nil means `Personality.standard`
  /// (docs/DATA.md, Personality).
  public var personality: Personality?
  public var updated: Int64
  /// The providers whose conversations stay on the login they started on;
  /// nil leaves each provider's default (Model logins).
  public var loginAffinity: [ModelLoginProvider]?
  /// The account's own picture: the id of a file in its file store
  /// (`files/<owner>/<avatar>`, docs/DATA.md, Files), or nil for its
  /// initials.
  public var avatar: String?
  /// Whether to sync a Work folder after an otherwise idle turn; nil is off.
  public var autoSyncWorkspaces: Bool?
  /// Omitted by older clients. An empty pins array explicitly clears pins.
  public var navigationLayout: NavigationLayout?
  /// Where a new Work chat works; nil means a new mount where the picked
  /// folder can be mounted (docs/DATA.md, Mounts).
  public var workPlace: WorkPlaceChoice?
  /// Whether a sub-agent gets a mount of its own; nil is yes.
  public var subagentMounts: Bool?
  /// Whether the sidebar's Pinned group is folded away; nil is no.
  public var pinnedFolded: Bool?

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
    fallbackModel: ModelRoute? = nil,
    backgroundModel: ModelRoute? = nil,
    profile: String = "",
    personality: Personality? = nil,
    updated: Int64 = 0,
    loginAffinity: [ModelLoginProvider]? = nil,
    avatar: String? = nil,
    autoSyncWorkspaces: Bool? = nil,
    navigationLayout: NavigationLayout? = nil,
    workPlace: WorkPlaceChoice? = nil,
    subagentMounts: Bool? = nil,
    pinnedFolded: Bool? = nil
  ) {
    self.owner = owner
    self.homeModel = homeModel
    self.homeThinking = homeThinking
    self.favorites = favorites
    self.titleModel = titleModel
    self.fallbackModel = fallbackModel
    self.backgroundModel = backgroundModel
    self.profile = profile
    self.personality = personality
    self.updated = updated
    self.loginAffinity = loginAffinity
    self.avatar = avatar
    self.autoSyncWorkspaces = autoSyncWorkspaces
    self.navigationLayout = navigationLayout
    self.workPlace = workPlace
    self.subagentMounts = subagentMounts
    self.pinnedFolded = pinnedFolded
  }
}
