/// What a `mount_workspace` call asks the computer to make (docs/DATA.md,
/// Mounts). Carried Kten-encoded in ``TunnelCallInput/request``.
public struct MountRequest: Codable, Sendable, Equatable {
  /// The Work folder picked, which names the mount.
  public var source: String
  /// The main agent's folder to make the mount from, with its local changes;
  /// nil mounts ``source`` as it is on the server.
  public var from: String?
  /// The conversation the mount is for.
  public var conversation: String
  public var title: String

  public init(source: String, from: String?, conversation: String, title: String) {
    self.source = source
    self.from = from
    self.conversation = conversation
    self.title = title
  }
}

/// A `mount_workspace` call's answer: the mount, or nil when the folder is
/// neither a Cairn workspace nor a Git repository, so it is used itself.
public struct MountAnswer: Codable, Sendable, Equatable {
  public var made: MountedFolder?

  public init(made: MountedFolder?) { self.made = made }
}
