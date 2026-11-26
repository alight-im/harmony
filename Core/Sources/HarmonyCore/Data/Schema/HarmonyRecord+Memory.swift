import KwiftDB

extension MemoryRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = MemoryRecord
    public var owner: String
    public var memory: String
    public init(owner: String, memory: String) { self.owner = owner; self.memory = memory }
    public var values: [Value] { [.text(owner), .text(memory)] }
  }
  public static var table: HarmonyTable { .memories }
  public var key: Key { Key(owner: owner, memory: memory) }
}

extension MemoryPageRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = MemoryPageRecord
    public var owner: String
    public var page: String
    public init(owner: String, page: String) { self.owner = owner; self.page = page }
    public var values: [Value] { [.text(owner), .text(page)] }
  }
  public static var table: HarmonyTable { .memoryPages }
  public var key: Key { Key(owner: owner, page: page) }
}

extension MemoryDocumentRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = MemoryDocumentRecord
    public var owner: String
    public init(owner: String) { self.owner = owner }
    public var values: [Value] { [.text(owner)] }
  }
  public static var table: HarmonyTable { .memoryDocuments }
  public var key: Key { Key(owner: owner) }
}

extension MemoryHistoryRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = MemoryHistoryRecord
    public var owner: String
    public var entry: Int64
    public init(owner: String, entry: Int64) { self.owner = owner; self.entry = entry }
    public var values: [Value] { [.text(owner), .number(Number(entry))] }
  }
  public static var table: HarmonyTable { .memoryHistory }
  public var key: Key { Key(owner: owner, entry: entry) }
}
