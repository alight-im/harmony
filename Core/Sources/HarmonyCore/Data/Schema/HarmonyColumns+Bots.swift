import KwiftDB

extension HarmonyColumns {
  static var botTasks: TableSchema {
    get throws {
      try TableSchema(name: HarmonyTable.botTasks.name,
        columns: [text("owner"), text("filter"), text("position"), text("bot")],
        primaryKey: ["owner", "filter", "position"])
    }
  }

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
          bool("enabled"), number("created"), number("updated"), text("computer", optional: true),
        ],
        primaryKey: ["owner", "bot"]
      )
    }
  }
}
