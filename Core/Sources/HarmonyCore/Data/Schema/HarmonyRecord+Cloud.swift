import KwiftDB

extension CloudComputerRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = CloudComputerRecord
    public var owner: String
    public init(owner: String) { self.owner = owner }
    public var values: [Value] { [.text(owner)] }
  }
  public static var table: HarmonyTable { .cloudComputers }
  public var key: Key { Key(owner: owner) }
}
