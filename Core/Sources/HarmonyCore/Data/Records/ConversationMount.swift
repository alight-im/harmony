/// A conversation's own mount of a Work folder, wanted or made
/// (docs/DATA.md, Mounts).
public struct ConversationMount: Codable, Sendable, Equatable {
  /// The mount the conversation's computer made.
  public struct Made: Codable, Sendable, Equatable {
    public var folder: MountedFolder
    /// The computer that made it, as the conversation names it: a tunnel
    /// device id, or nil for Cloud.
    public var device: String?

    public init(folder: MountedFolder, device: String?) {
      self.folder = folder
      self.device = device
    }
  }

  /// The Work folder picked for the conversation, which lists name it by;
  /// nil once another folder was picked, when only ``made`` is left to clean
  /// up.
  public var source: String?
  /// The folder the mount is made from when it is not ``source``: the main
  /// agent's, whose local changes a sub-agent's mount starts with.
  public var from: String?
  /// Nil until the computer has made it.
  public var made: Made?

  public init(source: String?, from: String? = nil, made: Made? = nil) {
    self.source = source
    self.from = from
    self.made = made
  }
}

extension ConversationRecord {
  /// The Work folder lists name the conversation by: the one picked, not the
  /// mount made of it.
  public var shownFolder: String? { mount?.source ?? folder }

  /// The mount of its own a sub-agent works in; nil when it shares the main
  /// agent's folder and for every other conversation.
  public var ownMountPath: String? {
    guard parent != nil, mount?.from != nil else { return nil }
    return mount?.made?.folder.path
  }

  /// Whether it is Work whose mount is still to be made, so nothing may run
  /// in its folder yet.
  public var awaitsMount: Bool { kind == .work && mount?.source != nil && mount?.made == nil }

  /// Only a stalled top-level Work mount can change its source. A sub-agent
  /// inherits its parent's folder, and a completed mount can contain edits.
  public var canRepairMount: Bool {
    awaitsMount && runState == .idle && failure != nil && safeguardStop == nil && parent == nil && botID == nil
      && review == nil && linkedApp == nil && mount?.from == nil && folder == mount?.source && coldBlob == nil
  }

  /// Whether calls of this conversation may run in `path` on `device`: a
  /// Work folder of the owner's there, or the mount that computer made for
  /// this conversation. Never while ``awaitsMount``.
  public func mayWork(in path: String, on device: String?, folders: [WorkFolderRecord]) -> Bool {
    guard !awaitsMount else { return false }
    if folders.contains(where: { $0.path == path && $0.device == device }) { return true }
    guard let made = mount?.made else { return false }
    return made.folder.path == path && made.device == device
  }
}
