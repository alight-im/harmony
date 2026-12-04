/// One row of the `memory_history` table: one edit of the profile or of a
/// memory page, for the review list.
public struct MemoryHistoryRecord: Codable, Sendable, Equatable, Identifiable {
  public var owner: String
  /// Position in the trail, from 0 for the oldest; the next edit takes the next number.
  public var entry: Int64
  public var at: Int64
  /// `profile` or `page`, or `work-profile` or `work-page` for Work memory
  /// (docs/DATA.md, Work memory), or ``instructionsKind``.
  public var kind: String
  /// The page the edit touched, or nil for the profile.
  public var title: String?
  public var detail: String
  /// What the edit changed, such as the facts folded in or the correction
  /// applied; nil when nothing more than `detail` is known.
  public var changes: String?
  /// Why the edit was made; nil when not known.
  public var reason: String?
  /// The id of the page the edit touched; nil for the profile and for page
  /// entries written before page ids were kept.
  public var page: String?
  /// The conversation whose exchange or tool call caused the edit; nil when
  /// no single conversation did (a hand edit, a personality rewrite, a fold
  /// of facts from several conversations' librarian pass). The
  /// conversation that caused an edit is never told about it (docs/DATA.md,
  /// Memory in prompts).
  public var conversation: String?

  public var id: Int64 { entry }

  /// Whether the entry is about Work memory.
  public var isWork: Bool { kind.hasPrefix("work-") }

  /// Whether the entry is about a page rather than a profile.
  public var isPage: Bool { kind == "page" || kind == "work-page" }

  /// The `kind` of a change to the conversation instructions the librarian
  /// keeps (docs/DATA.md, Conversation instructions).
  public static let instructionsKind = "conversation-instructions"

  /// Whether the entry is about the conversation instructions.
  public var isInstructions: Bool { kind == Self.instructionsKind }

  /// The `kind` of a profile entry.
  public static func profileKind(work: Bool) -> String { work ? "work-profile" : "profile" }

  /// The `kind` of a page entry.
  public static func pageKind(work: Bool) -> String { work ? "work-page" : "page" }

  public init(
    owner: String, entry: Int64, at: Int64, kind: String, title: String? = nil, detail: String,
    changes: String? = nil, reason: String? = nil, page: String? = nil, conversation: String? = nil
  ) {
    self.owner = owner
    self.entry = entry
    self.at = at
    self.kind = kind
    self.title = title
    self.detail = detail
    self.changes = changes
    self.reason = reason
    self.page = page
    self.conversation = conversation
  }
}
