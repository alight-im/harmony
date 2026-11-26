import KwiftDB

extension HarmonyColumns {
  static var searchTerms: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.searchTerms.name,
        columns: [text("owner"), text("term"), text("position"), text("conversation"), text("message")],
        primaryKey: ["owner", "term", "position"])
    }
  }

  static var searchBackfill: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.searchBackfill.name,
        columns: [text("owner"), text("after", optional: true), bool("done")],
        primaryKey: ["owner"])
    }
  }
}
