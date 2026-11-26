import KwiftDB

extension AppDataRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = AppDataRecord
    public var owner: String
    public var app: String
    public var key: String

    public init(owner: String, app: String, key: String) {
      self.owner = owner
      self.app = app
      self.key = key
    }

    public var values: [Value] { [.text(owner), .text(app), .text(key)] }
  }

  public static var table: HarmonyTable { .appData }
  public var key: Key { Key(owner: owner, app: app, key: dataKey) }
}

extension AppRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = AppRecord
    public var owner: String
    public var app: String

    public init(owner: String, app: String) {
      self.owner = owner
      self.app = app
    }

    public var values: [Value] { [.text(owner), .text(app)] }
  }

  public static var table: HarmonyTable { .apps }
  public var key: Key { Key(owner: owner, app: app) }
}

extension AppVersionRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = AppVersionRecord
    public var owner: String
    public var app: String
    public var version: String

    public init(owner: String, app: String, version: String) {
      self.owner = owner
      self.app = app
      self.version = version
    }

    public var values: [Value] { [.text(owner), .text(app), .text(version)] }
  }

  public static var table: HarmonyTable { .appVersions }
  public var key: Key { Key(owner: owner, app: app, version: version) }
}

extension AppCatalogRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = AppCatalogRecord
    public var app: String

    public init(app: String) { self.app = app }

    public var values: [Value] { [.text(app)] }
  }

  public static var table: HarmonyTable { .appCatalog }
  public var key: Key { Key(app: app) }
}
