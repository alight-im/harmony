import HarmonyCore

/// Turns V1 conversations into `conversations` rows.
enum ConversationMapper {
  /// Maps one conversation.
  ///
  /// - `pinned_at` and `archived_at` of 0 become nil; `last_reply_at` of 0 becomes nil.
  /// - `unread` is `last_reply_at > read_at`; `runState` is `idle`.
  /// - `provider` and `model` become `modelRoute` (nil when there is no model); `reasoning` becomes `thinking`.
  /// - `project` is the V1 project when it became one (nil for Work, Local and missing projects).
  /// - `activeLeaf` is the resolved leaf of the folded thread; `folder` is the `path` of `work.folder.<id>`.
  static func map(
    owner: String,
    conversation: LegacyConversation,
    project: String?,
    kind: ConversationKind,
    leaf: String?,
    folder: String?
  ) -> ConversationRecord {
    ConversationRecord(
      owner: owner,
      conversation: conversation.id,
      project: project,
      title: conversation.title,
      kind: kind,
      pinned: conversation.pinnedAt > 0 ? conversation.pinnedAt : nil,
      archived: conversation.archivedAt > 0 ? conversation.archivedAt : nil,
      runState: .idle,
      unread: conversation.lastReplyAt > conversation.readAt,
      lastReply: conversation.lastReplyAt > 0 ? conversation.lastReplyAt : nil,
      modelRoute: conversation.model.isEmpty ? nil : ModelRoute(provider: conversation.provider, model: conversation.model),
      thinking: conversation.reasoning.isEmpty ? nil : conversation.reasoning,
      activeLeaf: leaf,
      folder: folder,
      created: conversation.created,
      updated: conversation.updated
    )
  }

  /// The conversation's last-call token use from `context.<id>`, or nil.
  static func context(owner: String, conversation: String, setting: LegacyValue?) -> ConversationContextRecord? {
    guard let setting else { return nil }
    return ConversationContextRecord(
      owner: owner,
      conversation: conversation,
      prompt: setting.int("prompt"),
      output: setting.int("output"),
      route: LegacyRoute.route(setting),
      at: setting.int("at")
    )
  }

  /// The Work folder of the conversation from `work.folder.<id>`, or nil when none or empty.
  static func folder(setting: LegacyValue?) -> String? {
    guard let path = setting?.text("path"), !path.isEmpty else { return nil }
    return path
  }
}
