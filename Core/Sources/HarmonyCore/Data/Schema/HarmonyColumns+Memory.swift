import KwiftDB

/// Columns of the memory tables.
extension HarmonyColumns {
  static var memories: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.memories.name,
        columns: [
          text("owner"), text("memory"), text("text"), text("reason"), text("source"),
          text("durability", optional: true), number("created"),
        ],
        primaryKey: ["owner", "memory"],
        indexes: [IndexSchema(name: "by-created", columns: ["owner", "created"])]
      )
    }
  }

  static var memoryPages: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.memoryPages.name,
        columns: [
          text("owner"), text("page"), text("title"), text("summary"), text("content"),
          number("created"), number("updated"), bool("work", optional: true),
        ],
        primaryKey: ["owner", "page"]
      )
    }
  }

  static var memoryDocuments: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.memoryDocuments.name,
        columns: [
          text("owner"), text("document"), number("version"), text("voice", optional: true),
          number("manualEdited", optional: true),
          number("updated", optional: true), document("backfill"), text("work", optional: true),
          number("workVersion", optional: true), text("conversationInstructions", optional: true),
        ],
        primaryKey: ["owner"]
      )
    }
  }

  static var memoryHistory: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.memoryHistory.name,
        columns: [
          text("owner"), number("entry"), number("at"), text("kind"), text("title", optional: true), text("detail"),
          text("changes", optional: true), text("reason", optional: true), text("page", optional: true),
          text("conversation", optional: true),
        ],
        primaryKey: ["owner", "entry"]
      )
    }
  }
}
