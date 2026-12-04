/// Arguments of `harmony-tunnel-folders`: a listing of one folder on one of
/// the caller's computers (``FolderListing``).
public struct TunnelFolderList: Codable, Sendable, Equatable {
  /// The call's id, made by the caller so it can follow the call.
  public var call: String
  public var device: String
  /// Nil for the home folder.
  public var path: String?
  /// Request a bounded path check without returning directory entries.
  public var checkOnly: Bool?
  public var at: Int64

  public init(call: String, device: String, path: String?, checkOnly: Bool? = nil, at: Int64) {
    self.call = call
    self.device = device
    self.path = path
    self.checkOnly = checkOnly
    self.at = at
  }
}
