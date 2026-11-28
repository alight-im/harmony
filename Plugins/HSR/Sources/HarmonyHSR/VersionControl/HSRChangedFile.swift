/// One file a change touches: Harmony's `ChangedFile` on the plugin side.
public struct HSRChangedFile: Codable, Sendable, Hashable {
  public enum Status: String, Codable, Sendable, Hashable {
    case added
    case modified
    case deleted
    case renamed
  }

  public var path: String
  public var status: Status
  public var previousPath: String?
  /// Unified diff hunks; nil for a binary file.
  public var patch: String?

  public init(path: String, status: Status, previousPath: String? = nil, patch: String?) {
    self.path = path
    self.status = status
    self.previousPath = previousPath
    self.patch = patch
  }
}
