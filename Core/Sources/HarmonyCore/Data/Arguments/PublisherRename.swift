/// Arguments of `harmony-publisher-rename`: the publisher and its new name.
public struct PublisherRename: Codable, Sendable, Equatable {
  public var publisher: String
  public var name: String
  public var at: Int64

  public init(publisher: String, name: String, at: Int64) {
    self.publisher = publisher
    self.name = name
    self.at = at
  }
}
