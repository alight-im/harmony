/// Where a conversation works, given the folder picked for it: a new mount
/// of that folder's repository, or the folder itself (docs/DATA.md, Mounts).
public enum WorkPlaceChoice: String, Codable, Sendable, Equatable, CaseIterable {
  case mount
  case folder
}
