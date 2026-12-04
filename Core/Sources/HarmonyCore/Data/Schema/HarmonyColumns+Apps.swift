import KwiftDB

/// Columns of the App tables (PLUGIN_ARCHITECTURE.md, Every device holds only its
/// installed Apps; docs/DATA.md).
extension HarmonyColumns {
  static var appData: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.appData.name,
        columns: [
          text("owner"), text("app"), text("key"), Column(name: "value", type: .bytes), number("updated"),
        ],
        primaryKey: ["owner", "app", "key"]
      )
    }
  }

  static var apps: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.apps.name,
        columns: [
          text("owner"), text("app"), text("name"), bool("enabled"), text("current"), bool("builtIn"),
          number("updated"),
        ],
        primaryKey: ["owner", "app"]
      )
    }
  }

  static var appVersions: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.appVersions.name,
        columns: [
          text("owner"), text("app"), text("version"), text("file"), number("size"), text("sha256"),
          document("details", optional: false), number("uploaded"),
        ],
        primaryKey: ["owner", "app", "version"],
        // Whether any account still holds a package, without reading the
        // rest (PLUGIN_ARCHITECTURE.md, Serving packages).
        indexes: [IndexSchema(name: "by-sha256", columns: ["sha256"])]
      )
    }
  }

  static var appCatalog: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.appCatalog.name,
        columns: [
          text("app"), text("version"), text("file"), number("size"), text("sha256"),
          document("details", optional: false), list("sections"), number("updated"),
        ],
        primaryKey: ["app"]
      )
    }
  }
}
