import KwiftDB

extension PublisherRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = PublisherRecord
    public var publisher: String
    public init(publisher: String) { self.publisher = publisher }
    public var values: [Value] { [.text(publisher)] }
  }
  public static var table: HarmonyTable { .publishers }
  public var key: Key { Key(publisher: publisher) }
}
