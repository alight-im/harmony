// HSR script SDK: account settings available to Work scripts.

extension HSR {
  /// The account's settings.
  public static var settings: HSRSettings { HSRSettings() }
}

/// Account preferences exposed to a Work script.
public struct HSRNavigationLayout: Codable, Equatable, Sendable {
  public var order: [String]
  public var pins: [String]

  public init(order: [String], pins: [String]) {
    self.order = order
    self.pins = pins
  }
}

/// A Work folder registered by the owner. A nil device identifies Cloud.
public struct HSRWorkFolder: Codable, Equatable, Sendable {
  public let id: String
  public let device: String?
  public let path: String

  /// Identifies the selected path and machine as well as the registration.
  public init(id: String, device: String?, path: String) {
    self.id = id
    self.device = device
    self.path = path
  }
}

/// Selects a folder for a failed mount without submitting the message.
public struct HSRMountRepair: Codable, Sendable {
  public let conversation: String
  public let folder: HSRWorkFolder
}

public struct HSRSettings: Sendable {
  /// Lists the account's registered Work folders, including Cloud.
  public func workFolders() throws -> [HSRWorkFolder] {
    try HSRRemoteCall.call(
      plugin: "HSR", operation: "settings.workFolders", request: HSRPackageRequest(), as: [HSRWorkFolder].self)
  }

  /// Repairs a failed mount on the same computer. The owner retries separately.
  public func setMountFolder(_ folder: HSRWorkFolder, in conversation: String) throws {
    _ = try HSRRemoteCall.call(
      plugin: "HSR", operation: "settings.setMountFolder",
      request: HSRMountRepair(conversation: conversation, folder: folder), as: Bool.self)
  }

  /// Whether a completed, idle Work turn automatically syncs its folder.
  public func autoSyncWorkspaces() throws -> Bool {
    try HSRRemoteCall.call(
      plugin: "HSR", operation: "settings.autoSyncWorkspaces", request: HSRPackageRequest(), as: Bool.self)
  }

  /// Enables or disables automatic Work folder sync for the account.
  public func setAutoSyncWorkspaces(_ enabled: Bool) throws {
    _ = try HSRRemoteCall.call(
      plugin: "HSR", operation: "settings.setAutoSyncWorkspaces", request: enabled, as: Bool.self)
  }

  /// Where a new Work chat works: `mount` (a new mount of the picked
  /// folder's repository, the default) or `folder`.
  public func workPlace() throws -> String {
    try HSRRemoteCall.call(plugin: "HSR", operation: "settings.workPlace", request: HSRPackageRequest(), as: String.self)
  }

  /// Sets where new Work chats work: `mount` or `folder`.
  public func setWorkPlace(_ place: String) throws {
    _ = try HSRRemoteCall.call(plugin: "HSR", operation: "settings.setWorkPlace", request: place, as: Bool.self)
  }

  /// Whether sub-agents get mounts of their own.
  public func subagentMounts() throws -> Bool {
    try HSRRemoteCall.call(
      plugin: "HSR", operation: "settings.subagentMounts", request: HSRPackageRequest(), as: Bool.self)
  }

  /// Gives sub-agents mounts of their own, or the main agent's folder.
  public func setSubagentMounts(_ own: Bool) throws {
    _ = try HSRRemoteCall.call(plugin: "HSR", operation: "settings.setSubagentMounts", request: own, as: Bool.self)
  }

  /// The mounts computers kept when their chats were deleted, one line each:
  /// the computer, the folder and why it was kept.
  public func keptMounts() throws -> [String] {
    try HSRRemoteCall.call(
      plugin: "HSR", operation: "settings.keptMounts", request: HSRPackageRequest(), as: [String].self)
  }

  /// The computer the Bot and its tasks run on, by name; `none` without one.
  public func botComputer() throws -> String {
    try HSRRemoteCall.call(plugin: "HSR", operation: "settings.botComputer", request: HSRPackageRequest(), as: String.self)
  }

  /// Chooses the computer the Bot and its tasks run on, by its name, or
  /// `none`. Only the person's own chats may; a Bot cannot.
  public func setBotComputer(_ name: String) throws {
    _ = try HSRRemoteCall.call(plugin: "HSR", operation: "settings.setBotComputer", request: name, as: Bool.self)
  }

  /// More destination IDs and pinned tabs in display order. Empty arrays use defaults.
  public func navigationLayout() throws -> HSRNavigationLayout {
    try HSRRemoteCall.call(
      plugin: "HSR", operation: "settings.navigationLayout", request: HSRPackageRequest(), as: HSRNavigationLayout.self)
  }

  /// Use app/<id> for installed apps. Pin up to two built-in destinations.
  public func setNavigationLayout(_ layout: HSRNavigationLayout) throws {
    _ = try HSRRemoteCall.call(
      plugin: "HSR", operation: "settings.setNavigationLayout", request: layout, as: Bool.self)
  }
}
