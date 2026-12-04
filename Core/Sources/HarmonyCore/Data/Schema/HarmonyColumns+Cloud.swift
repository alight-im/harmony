import KwiftDB

/// Columns of the `cloud_computers` table (docs/DATA.md, Where a conversation
/// works).
extension HarmonyColumns {
  static var cloudComputers: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.cloudComputers.name,
        columns: [
          text("owner"), text("desired"), text("state"), text("sandbox", optional: true),
          text("error", optional: true), text("work"), number("updated"),
        ],
        primaryKey: ["owner"],
        // The Cloud worker's queue: only rows with a change to make.
        indexes: [IndexSchema(name: "work", columns: ["work", "updated"])]
      )
    }
  }
}
