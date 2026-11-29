import KwiftDB

/// Columns of the publishers table (docs/DATA.md, Publishers).
extension HarmonyColumns {
  static var publishers: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.publishers.name,
        columns: [text("publisher"), text("name"), list("members"), number("updated")],
        primaryKey: ["publisher"]
      )
    }
  }
}
