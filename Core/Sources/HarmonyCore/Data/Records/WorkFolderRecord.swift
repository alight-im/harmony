/// One row of the `work_folders` table: a folder Work conversations can act in.
public struct WorkFolderRecord: Codable, Sendable, Equatable, Identifiable {
  /// The managed Work directory inside the owner's persistent Cloud sandbox.
  public static let cloudDefault = "/data/work"

  public var owner: String
  /// The folder id.
  public var folder: String
  public var path: String
  /// The computer the folder is on, or nil for the server itself.
  public var device: String?

  public var id: String { folder }

  public init(owner: String, folder: String, path: String, device: String? = nil) {
    self.owner = owner
    self.folder = folder
    self.path = path
    self.device = device
  }
}
