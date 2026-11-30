import Foundation
import HarmonyCore

/// An App as the Plugins pages show it (PLUGIN_ARCHITECTURE.md, The Plugins
/// page), made from its synced ``AppListing``.
struct Plugin: Identifiable, Hashable, Sendable {
  let id: String
  /// The App's name, such as "Aven".
  var name: String
  /// One line under the name in lists.
  var tagline: String
  /// Its publisher's name, shown as "By …" and in the information table:
  /// the publisher's own, kept once for all its Apps.
  var publisher: String
  /// The long description on its page, cut to three lines until "More".
  var summary: String
  var icon: PluginIcon
  /// Whether the account has it.
  var isInstalled: Bool
  /// Whether it is enabled: every device keeps it and Work can use it.
  var isEnabled: Bool
  /// Whether Harmony ships it: it can be disabled, not removed.
  var isBuiltIn: Bool
  /// Which lists of the Plugins page it appears in.
  var shelves: Set<PluginShelf>
  /// Example requests shown as cards on its page, each starting a chat.
  var prompts: [String]
  /// Its components: a UI, an HSR plugin.
  var hasUI: Bool
  var hasPlugin: Bool
  /// The executables its plugin runs on the computer (`HostTools`).
  var hostTools: [String] = []
  /// Its HSR plugin's functions: all of them for an App without groups,
  /// the ungrouped ones for an App with groups.
  var functions: [AppDetails.Function]
  /// Its groups of functions, each read a page at a time; empty for most Apps.
  var groups: [AppDetails.Group] = []
  /// How many functions it has in all, groups included.
  var functionCount = 0
  /// The skills it brings.
  var skills: [PluginSkill]
  /// The accounts connected to it.
  var accounts: [PluginAccount]
  /// The version shown, and the account's kept versions, newest first.
  var version: String
  /// The SHA-256 of the current version's `.hsr`, checked before installing it.
  var sha256: String
  var versions: [String]
  /// "Read", or "Read and Write".
  var capabilities: String
  /// Its publisher's id, which a rename names.
  var publisherID = ""
  /// Whether the account may rename its publisher.
  var canRenamePublisher = false

  /// Whether it is the HSR App, which cannot be disabled or removed.
  var isAlwaysEnabled: Bool { id == "hsr" }

  /// What the assistant may do with it, from its functions.
  var permission: String { capabilities == "Read" ? "Allow read" : "Allow all" }

  /// The information table at the bottom of its page.
  var information: [PluginFact] {
    [
      PluginFact(label: "Capabilities", value: capabilities),
      PluginFact(label: "Publisher", value: publisher),
      PluginFact(label: "Version", value: version),
    ]
  }

  /// - Parameter icon: The App's icon, once downloaded; the indigo box until then.
  init(_ listing: AppListing, icon picture: Data? = nil) {
    id = listing.app
    name = listing.details.name
    hostTools = listing.details.hostTools ?? []
    tagline = listing.details.summary
    publisher = listing.publisherDisplayName
    publisherID = listing.details.publisher
    canRenamePublisher = listing.canRenamePublisher ?? false
    summary = listing.details.description
    icon = picture.map(PluginIcon.picture) ?? .app
    isInstalled = listing.installed
    isEnabled = listing.enabled
    isBuiltIn = listing.builtIn
    shelves = Set(listing.sections.map { $0 == .popular ? .popular : .newAndNoteworthy })
    prompts = []
    hasUI = listing.details.hasUI
    hasPlugin = listing.details.hasPlugin
    functions = listing.details.functions
    groups = listing.details.groups ?? []
    functionCount = listing.details.totalFunctions
    skills = []
    accounts = []
    version = listing.version
    sha256 = listing.sha256
    versions = listing.versions
    capabilities = listing.details.capabilities
  }
}

/// A list on the Plugins page that an App can appear in.
enum PluginShelf: Hashable, Sendable {
  case popular
  case newAndNoteworthy

  /// The list's title.
  var title: String {
    switch self {
    case .popular: "Popular"
    case .newAndNoteworthy: "New & Noteworthy"
    }
  }
}
