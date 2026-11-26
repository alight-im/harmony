/// `harmony-conversation-context`: how full a conversation's context is
/// (docs/DATA.md, Context).
struct ConversationContextUse: Codable, Sendable {
  var owner: String
  var conversation: String
  /// The tokens the last model request's context held, as its provider counted them.
  var tokens: Int64
  /// The model's context capacity.
  var contextLimit: Int64
  /// The separate threshold at which the history compacts.
  var compactionTarget: Int64
}
