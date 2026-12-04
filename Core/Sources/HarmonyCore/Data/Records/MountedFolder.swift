/// The version control that made a mount.
public enum MountSystem: String, Codable, Sendable, Equatable {
  /// A Cairn workspace (`cairn mount`).
  case cairn
  /// A Git worktree on a branch of its own (`git worktree add`).
  case git
}

/// A mount as the computer that made it reports it.
public struct MountedFolder: Codable, Sendable, Equatable {
  /// The folder to work in: the picked folder's counterpart in the mount.
  public var path: String
  /// The mount's own root, which is what cleaning up removes.
  public var root: String
  public var system: MountSystem

  public init(path: String, root: String, system: MountSystem) {
    self.path = path
    self.root = root
    self.system = system
  }
}
