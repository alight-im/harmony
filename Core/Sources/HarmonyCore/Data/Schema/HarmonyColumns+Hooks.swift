import KwiftDB

/// Columns of the public hook tables (docs/HOOKS.md, Data) and of the
/// accounts' Alight programs (docs/DATA.md, Sign-in).
extension HarmonyColumns {
  static var hookRequests: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.hookRequests.name,
        columns: [
          text("owner"), text("hook"), text("actor"), text("kind"), text("review"),
          text("organization", optional: true), text("seat", optional: true), text("subject"),
          document("callback", optional: false), number("at"),
        ],
        primaryKey: ["owner", "hook"],
        indexes: [IndexSchema(name: "by-time", columns: ["owner", "at"])]
      )
    }
  }

  static var accountPrograms: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.accountPrograms.name,
        columns: [text("owner"), list("programs", optional: false), number("verified")],
        primaryKey: ["owner"]
      )
    }
  }
}
