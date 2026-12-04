import Foundation

/// Shared browser data. Every entry is stored and replicated independently.
public enum BrowserEntry: Codable, Equatable, Sendable, Identifiable {
  /// One identity shared by any number of spaces. Its website data stays on the device.
  case profile(Profile)
  /// A browser space. The single AI space occupies position zero without a profile.
  case space(Space)
  /// A live tab or a favorite that belongs to a profile.
  case tab(Tab)
  /// A folder for pinned tabs.
  case folder(Folder)
  /// Account-wide auto-archive preference.
  case retention(Retention)

  /// A profile's stable identity also names its local website data store.
  public struct Profile: Codable, Equatable, Sendable, Identifiable {
    /// Opaque profile identifier, unique inside the account.
    public let id: String
    /// User-visible profile name.
    public var name: String
    /// Creates a profile without any shared session data.
    public init(id: String, name: String) { self.id = id; self.name = name }
  }

  /// A named group of tabs in the horizontal strip.
  public struct Space: Codable, Equatable, Sendable, Identifiable {
    /// Stable space identity.
    public let id: String
    /// The profile that provides this space's local browsing session.
    public var profile: String
    /// Display name.
    public var name: String
    /// Sort position relative to HarmonyAI.
    public var order: Int
    /// Symbol representing this space in the switcher.
    public var icon: String
    /// Creates a space in an existing profile.
    public init(id: String, profile: String, name: String, order: Int, icon: String = "safari") {
      self.id = id
      self.profile = profile
      self.name = name
      self.order = order
      self.icon = icon
    }
  }

  /// An independently synchronized folder.
  public struct Folder: Codable, Equatable, Sendable, Identifiable {
    /// Stable folder identifier.
    public let id: String
    /// Space owning this folder and its descendants.
    public let space: String
    /// Parent folder, or nil for a root.
    public let parent: String?
    /// Display name.
    public var name: String
    /// Makes a folder inside a space.
    public init(id: String, space: String, parent: String?, name: String) {
      self.id = id
      self.space = space
      self.parent = parent
      self.name = name
    }
  }

  /// Exactly one home for a tab, including profile-wide favorites.
  public enum Placement: Codable, Equatable, Sendable {
    /// Temporary tab.
    case today(space: String)
    /// Persistent tab at the root of a space or inside a folder.
    case pinned(space: String, folder: String?)
    /// Visible in every space of this profile.
    case favorite(profile: String)

    /// Whether this tab appears in the supplied space.
    public func belongs(to space: Space) -> Bool {
      switch self {
      case .today(let id), .pinned(let id, _): id == space.id
      case .favorite(let id): id == space.profile
      }
    }
  }

  /// One browser tab. Selection is device local, activity is shared.
  public struct Tab: Codable, Equatable, Sendable, Identifiable {
    /// Stable identity across navigation, archiving and restoration.
    public let id: String
    /// The tab's location in the sidebar.
    public var placement: Placement
    /// The address to reopen.
    public var url: String
    /// The most recent page title.
    public var title: String
    /// Sort position in the tab strip.
    public var position: Int64
    /// Latest use on any device in milliseconds since the epoch.
    public var active: Int64
    /// Makes a tab with a device-minted identity.
    public init(id: String, placement: Placement, url: String, title: String, at: Int64) {
      self.id = id
      self.placement = placement
      self.url = url
      self.title = title
      position = at
      active = at
    }

    /// The first instant at which the tab can be automatically archived.
    public func expires(_ policy: Retention) -> Int64? {
      guard case .today = placement, policy != .never else { return nil }
      let (time, overflow) = active.addingReportingOverflow(Int64(policy.rawValue) * 3_600_000)
      return overflow ? nil : time
    }
  }

  /// Hours of inactivity before an ordinary tab enters the archive.
  public enum Retention: Int, Codable, Sendable, CaseIterable {
    /// Manual archiving only.
    case never = 0
    /// Half a day.
    case halfDay = 12
    /// One day.
    case day = 24
    /// One week.
    case week = 168
    /// Thirty days.
    case month = 720
  }

  /// Primary key within the account's browser namespace.
  public var id: String {
    switch self {
    case .profile(let value): "profile:\(value.id)"
    case .space(let value): "space:\(value.id)"
    case .tab(let value): "tab:\(value.id)"
    case .folder(let value): "folder:\(value.id)"
    case .retention: "retention"
    }
  }

  /// Namespace containing the live working set.
  public static let live = "harmony-browser"
  /// Namespace ordered by descending archive date.
  public static let archive = "harmony-browser-archive"

  /// Reverse chronological position with a unique tie breaker.
  public static func archiveKey(for tab: Tab, at time: Int64) -> String {
    let stamp = String(UInt64.max - UInt64(clamping: time), radix: 16)
    return String(repeating: "0", count: 16 - stamp.count) + ":" + tab.id
  }
}
