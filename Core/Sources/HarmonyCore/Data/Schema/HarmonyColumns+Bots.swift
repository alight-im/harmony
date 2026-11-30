import KwiftDB

extension HarmonyColumns {
  static var botWakes: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.botWakes.name,
        columns: [text("owner"), text("bot"), text("timer"), number("due"), number("created")],
        primaryKey: ["owner", "bot", "timer", "due"])
    }
  }

  static var bots: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.bots.name,
        columns: [
          text("owner"), text("bot"), text("kind"), text("name"), text("instructions"),
          bool("enabled"), number("created"), number("updated"),
        ],
        primaryKey: ["owner", "bot"]
      )
    }
  }
}
