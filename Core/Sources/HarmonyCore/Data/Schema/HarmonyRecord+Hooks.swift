import KwiftDB

extension HookRequestRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = HookRequestRecord
    public var owner: String
    public var hook: String
    public init(owner: String, hook: String) { self.owner = owner; self.hook = hook }
    public var values: [Value] { [.text(owner), .text(hook)] }
  }
  public static var table: HarmonyTable { .hookRequests }
  public var key: Key { Key(owner: owner, hook: hook) }
}

extension AccountProgramsRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = AccountProgramsRecord
    public var owner: String
    public init(owner: String) { self.owner = owner }
    public var values: [Value] { [.text(owner)] }
  }
  public static var table: HarmonyTable { .accountPrograms }
  public var key: Key { Key(owner: owner) }
}
