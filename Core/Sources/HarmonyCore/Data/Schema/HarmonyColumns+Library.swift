import KwiftDB

/// Columns of the tables that hold files, artifacts, pages and Work settings.
extension HarmonyColumns {
  static var files: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.files.name,
        columns: [
          text("owner"), text("file"), text("filename"), text("mimeType"), number("size"),
          text("location", optional: true), number("created"), text("conversation", optional: true),
          text("message", optional: true), text("source", optional: true),
        ],
        primaryKey: ["owner", "file"],
        indexes: [IndexSchema(name: "by-created", columns: ["owner", "created"])]
      )
    }
  }

  static var artifacts: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.artifacts.name,
        columns: [
          text("owner"), text("artifact"), text("type"), text("title"), text("language", optional: true),
          text("content"), text("conversation", optional: true), text("message", optional: true),
          text("project", optional: true), number("created"), number("updated"),
        ],
        primaryKey: ["owner", "artifact"],
        indexes: [byProject]
      )
    }
  }

  static var pages: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.pages.name,
        columns: [
          text("owner"), text("page"), text("parent", optional: true), text("title"),
          text("icon", optional: true), text("section", optional: true), list("blocks"), number("order"),
          text("project", optional: true), number("version"), text("changedBy", optional: true),
          text("legacyBlocks", optional: true), number("created"), number("updated"),
        ],
        primaryKey: ["owner", "page"],
        indexes: [byProject]
      )
    }
  }

  static var conversationContexts: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.conversationContexts.name,
        columns: [
          text("owner"), text("conversation"), number("prompt"), number("output"), document("route"), number("at"),
        ],
        primaryKey: ["owner", "conversation"]
      )
    }
  }

  static var workFolders: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.workFolders.name,
        columns: [text("owner"), text("folder"), text("path"), text("device", optional: true)],
        primaryKey: ["owner", "folder"]
      )
    }
  }
}
