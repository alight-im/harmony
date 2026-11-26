import HarmonyCore

/// Arguments of `harmony-conversation-title`: the title written for a
/// conversation after its first reply, in place of `replacing`.
struct ConversationTitleWrite: Codable, Sendable {
  var owner: String
  var conversation: String
  /// The title the conversation had when the reply began; a title changed
  /// since then, such as by a rename, stays.
  var replacing: String
  var title: String
}
