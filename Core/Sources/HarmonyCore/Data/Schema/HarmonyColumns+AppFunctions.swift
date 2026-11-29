import KwiftDB

/// Columns of the app_functions table (docs/DATA.md, App functions).
extension HarmonyColumns {
  static var appFunctions: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.appFunctions.name,
        columns: [
          text("app"), text("version"), text("function"), text("group"), text("header"), text("description"),
          text("access"), number("order"),
        ],
        primaryKey: ["app", "version", "function"]
      )
    }
  }
}
