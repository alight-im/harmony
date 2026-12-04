import KwiftDB

/// The column lists of Harmony's tables.
///
/// Column names and types match the `Codable` records field for field
/// (`ValueEncoder` stores `Int64` times as numbers, enums as text, nested
/// structs as documents, arrays as lists, and leaves out nil optionals, which
/// is why every optional record field is an optional column).
enum HarmonyColumns {
  static func text(_ name: String, optional: Bool = false) -> Column { Column(name: name, type: .text, optional: optional) }
  static func number(_ name: String, optional: Bool = false) -> Column { Column(name: name, type: .number, optional: optional) }
  static func bool(_ name: String, optional: Bool = false) -> Column { Column(name: name, type: .bool, optional: optional) }
  static func document(_ name: String, optional: Bool = true) -> Column { Column(name: name, type: .document, optional: optional) }
  static func list(_ name: String, optional: Bool = false) -> Column { Column(name: name, type: .list, optional: optional) }
  static func stream(_ name: String) -> Column { Column(name: name, type: .stream, optional: true) }

  /// The index each table that projects group has (docs/DATA.md, Projects).
  static let byProject = IndexSchema(name: "by-project", columns: ["owner", "project"])
  /// Finds a conversation's sub-agents, so following them reads and watches
  /// only them, not every conversation of the account.
  static let byParent = IndexSchema(name: "by-parent", columns: ["owner", "parent"])
  /// Finds a conversation's tool calls on computers, so following its scripts
  /// reads and watches only them, not every call of the account.
  static let byConversation = IndexSchema(name: "by-conversation", columns: ["owner", "conversation"])

  static var projects: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.projects.name,
        columns: [
          text("owner"), text("project"), text("title"), text("description", optional: true),
          number("archived", optional: true), number("created"), number("updated"),
          number("pinned", optional: true),
        ],
        primaryKey: ["owner", "project"]
      )
    }
  }

  static var conversations: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.conversations.name,
        columns: [
          text("owner"), text("conversation"), text("project", optional: true), text("title"), text("kind"),
          number("pinned", optional: true), number("archived", optional: true),
          text("runState"), bool("unread"), number("lastReply", optional: true),
          document("modelRoute"), text("thinking", optional: true), text("activeLeaf", optional: true),
          text("folder", optional: true), bool("bashMode", optional: true), number("created"), number("updated"),
          text("failure", optional: true), document("unsent"), text("temporary", optional: true),
          list("logins", optional: true), text("generatedTitle", optional: true),
          list("loadedTools", optional: true),
          number("contextTokens", optional: true), number("contextLimit", optional: true),
          number("compactionTarget", optional: true),
          text("parent", optional: true), list("steering", optional: true), list("events", optional: true),
          document("upgrade"), text("device", optional: true),
          text("review", optional: true), text("linkedApp", optional: true),
          document("coldBlob"), document("mount"), document("safeguardStop"),
        ],
        primaryKey: ["owner", "conversation"],
        indexes: [byProject, byParent]
      )
    }
  }

  static var conversationIndex: TableSchema {
    get throws {
      try TableSchema(name: HarmonyTable.conversationIndex.name,
        columns: [text("owner"), text("position"), document("conversation", optional: false)],
        primaryKey: ["owner", "position"])
    }
  }

  static var projectConversationIndex: TableSchema {
    get throws {
      try TableSchema(name: HarmonyTable.projectConversationIndex.name,
        columns: [text("owner"), text("project"), text("position"), document("conversation", optional: false)],
        primaryKey: ["owner", "project", "position"])
    }
  }

  static var messages: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.messages.name,
        columns: [
          text("owner"), text("conversation"), text("message"), text("parent", optional: true),
          text("role"), text("text"), text("thinking", optional: true), list("parts"), list("blocks"), list("attachments"),
          text("state"), text("failure", optional: true), document("model"), document("usage"),
          stream("textStream"), stream("thinkingStream"), number("created"), number("updated"),
        ],
        primaryKey: ["owner", "conversation", "message"]
      )
    }
  }

  static var commands: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.commands.name,
        columns: [
          text("owner"), text("command"), text("kind"), text("conversation"), text("message", optional: true),
          document("modelRoute"), text("thinking", optional: true), text("state"), text("failure", optional: true),
          text("instance", optional: true), number("lease", optional: true),
          number("created"), number("updated"),
        ],
        primaryKey: ["owner", "command"],
        indexes: [IndexSchema(name: "queue", columns: ["state", "created"])]
      )
    }
  }

  static var preferences: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.preferences.name,
        columns: [
          text("owner"), document("homeModel"), text("homeThinking", optional: true), list("favorites"),
          document("titleModel"), document("fallbackModel"), document("backgroundModel"),
          text("profile"), text("personality", optional: true), number("updated"), list("loginAffinity", optional: true),
          text("avatar", optional: true), bool("autoSyncWorkspaces", optional: true), document("navigationLayout"),
          text("workPlace", optional: true), bool("subagentMounts", optional: true),
          bool("pinnedFolded", optional: true),
        ],
        primaryKey: ["owner"]
      )
    }
  }

  static var recordings: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.recordings.name,
        columns: [
          text("owner"), number("started"), text("session", optional: true), number("updated"),
        ],
        primaryKey: ["owner"]
      )
    }
  }

  static var providers: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.providers.name,
        columns: [
          text("provider"), text("name"), bool("available"), list("models"),
          Column(name: "harmonyServes", type: .bool, optional: true),
        ],
        primaryKey: ["provider"]
      )
    }
  }

  static var promptCaches: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.promptCaches.name,
        columns: [
          text("owner"), text("model"), text("instructions"), text("profile"), text("pages"), list("tools"),
          number("expires"), number("updated"), number("memoryEntries", optional: true),
        ],
        primaryKey: ["owner", "model"]
      )
    }
  }

  static var folderInstructions: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.folderInstructions.name,
        columns: [
          text("owner"), text("conversation"), text("folder"), text("device"), text("text", optional: true),
          bool("textCut"), list("skills"), bool("moreSkills"), text("problem", optional: true), number("read"),
          Column(name: "stale", type: .bool, optional: true),
        ],
        primaryKey: ["owner", "conversation"]
      )
    }
  }

  static var deviceLogs: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.deviceLogs.name,
        columns: [
          text("owner"), text("device"), text("entry"), text("level"), text("label"), text("message"),
          text("metadata", optional: true), number("at"),
        ],
        primaryKey: ["owner", "device", "entry"]
      )
    }
  }
}
