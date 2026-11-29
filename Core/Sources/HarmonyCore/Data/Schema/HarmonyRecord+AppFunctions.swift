import KwiftDB

extension AppFunctionRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = AppFunctionRecord
    public var app: String
    public var version: String
    public var function: String
    public init(app: String, version: String, function: String) {
      self.app = app
      self.version = version
      self.function = function
    }
    public var values: [Value] { [.text(app), .text(version), .text(function)] }
  }
  public static var table: HarmonyTable { .appFunctions }
  public var key: Key { Key(app: app, version: version, function: function) }
}
