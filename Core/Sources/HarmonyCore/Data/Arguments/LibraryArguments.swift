import AlightPaperKit

/// Arguments of `harmony-page-save`: the whole page as it should be
/// (docs/PAGES.md, Operations).
public struct PageSave: Codable, Sendable, Equatable {
  public var page: String
  public var parent: String?
  public var title: String
  public var icon: String?
  public var section: String?
  /// The page's content, typed.
  public var blocks: [PageBlock]
  /// Position among siblings, ascending.
  public var order: Double
  /// The project the page belongs to, or nil.
  public var project: String?
  /// When given, the save is refused unless the page is at this version:
  /// the version the writer read.
  public var expectedVersion: Int64?
  /// The App whose plugin makes the change; nil for the person or Harmony's
  /// own agent. That App's hooks are not told of it.
  public var app: String?
  /// The time of the change, in milliseconds since 1970.
  public var at: Int64

  public init(
    page: String, parent: String? = nil, title: String, icon: String? = nil,
    section: String? = nil, blocks: [PageBlock] = [], order: Double = 0, project: String? = nil,
    expectedVersion: Int64? = nil, app: String? = nil, at: Int64
  ) {
    self.page = page
    self.parent = parent
    self.title = title
    self.icon = icon
    self.section = section
    self.blocks = blocks
    self.order = order
    self.project = project
    self.expectedVersion = expectedVersion
    self.app = app
    self.at = at
  }
}

/// Arguments of `harmony-page-delete`.
public struct PageTarget: Codable, Sendable, Equatable {
  public var page: String
  /// The App whose plugin deletes the page; nil for the person or Harmony's
  /// own agent. That App's hooks are not told of it.
  public var app: String?
  /// The time of the change, in milliseconds since 1970; hooks report it.
  public var at: Int64?

  public init(page: String, app: String? = nil, at: Int64? = nil) {
    self.page = page
    self.app = app
    self.at = at
  }
}

/// Arguments of `harmony-artifact-save`: the whole artifact as it should be.
public struct ArtifactSave: Codable, Sendable, Equatable {
  public var artifact: String
  public var type: ArtifactKind
  public var title: String
  /// The language of a `code` artifact.
  public var language: String?
  public var content: String
  /// Where it was made; nil when a person made it.
  public var conversation: String?
  public var message: String?
  /// The project it belongs to, or nil.
  public var project: String?
  /// The time of the change, in milliseconds since 1970.
  public var at: Int64

  public init(
    artifact: String, type: ArtifactKind, title: String, language: String? = nil, content: String,
    conversation: String? = nil, message: String? = nil, project: String? = nil, at: Int64
  ) {
    self.artifact = artifact
    self.type = type
    self.title = title
    self.language = language
    self.content = content
    self.conversation = conversation
    self.message = message
    self.project = project
    self.at = at
  }
}

/// Arguments of `harmony-artifact-delete`.
public struct ArtifactTarget: Codable, Sendable, Equatable {
  public var artifact: String
  public init(artifact: String) { self.artifact = artifact }
}

/// Arguments of `harmony-work-folder-save`.
public struct WorkFolderSave: Codable, Sendable, Equatable {
  /// The folder id, a lowercase UUID the app made.
  public var folder: String
  public var path: String
  /// The computer the folder is on, or nil for the server.
  public var device: String?
  public init(folder: String, path: String, device: String? = nil) {
    self.folder = folder
    self.path = path
    self.device = device
  }
}

/// Replace a failed mount's source with a saved Work folder. Both the
/// failed selection and the replacement are checked against the live rows.
public struct WorkFolderRepair: Codable, Sendable, Equatable {
  public let conversation: String
  public let device: String?
  public let source: String
  public let revision: Int64
  public let folder: String
  public let path: String
  public let at: Int64

  /// Targets the exact failure the person saw and the path they selected.
  public init(conversation: String, device: String?, source: String, revision: Int64, folder: String, path: String, at: Int64) {
    self.conversation = conversation
    self.device = device
    self.source = source
    self.revision = revision
    self.folder = folder
    self.path = path
    self.at = at
  }
}

/// Arguments of `harmony-work-folder-delete`.
public struct WorkFolderTarget: Codable, Sendable, Equatable {
  public var folder: String
  public init(folder: String) { self.folder = folder }
}

/// Arguments of `harmony-conversation-instructions-save`: a person's edit of
/// the conversation instructions the librarian keeps.
public struct ConversationInstructionsSave: Codable, Sendable, Equatable {
  /// The instructions, as Markdown; empty clears them.
  public var instructions: String
  public var at: Int64
  public init(instructions: String, at: Int64) {
    self.instructions = instructions
    self.at = at
  }
}

/// Arguments of `harmony-memory-document-save`: a person's edit of the profile.
public struct MemoryDocumentSave: Codable, Sendable, Equatable {
  /// The profile, as Markdown.
  public var document: String
  public var at: Int64
  public init(document: String, at: Int64) {
    self.document = document
    self.at = at
  }
}

/// Arguments of `harmony-memory-delete`.
public struct MemoryTarget: Codable, Sendable, Equatable {
  public var memory: String
  public init(memory: String) { self.memory = memory }
}

/// Arguments of `harmony-memory-page-save`: a person's edit of a page's content.
public struct MemoryPageSave: Codable, Sendable, Equatable {
  public var page: String
  /// The page, as Markdown without its title.
  public var content: String
  public var at: Int64
  public init(page: String, content: String, at: Int64) {
    self.page = page
    self.content = content
    self.at = at
  }
}

/// Arguments of `harmony-memory-page-delete`.
public struct MemoryPageTarget: Codable, Sendable, Equatable {
  public var page: String
  /// When a deletion was asked for, for its `memory_history` entry; nil from
  /// an app that does not send it, whose entry takes the page's last update.
  public var at: Int64?
  public init(page: String, at: Int64? = nil) {
    self.page = page
    self.at = at
  }
}
