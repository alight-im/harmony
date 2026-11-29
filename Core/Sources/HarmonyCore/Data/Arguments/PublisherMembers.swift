/// The arguments of `harmony-publisher-members` (docs/DATA.md, Publishers):
/// accounts to add to and remove from a publisher's members.
public struct PublisherMembers: Codable, Sendable, Equatable {
  public var publisher: String
  /// Account ids to add.
  public var add: [String]
  /// Account ids to remove.
  public var remove: [String]
  public var at: Int64

  public init(publisher: String, add: [String] = [], remove: [String] = [], at: Int64) {
    self.publisher = publisher
    self.add = add
    self.remove = remove
    self.at = at
  }
}
