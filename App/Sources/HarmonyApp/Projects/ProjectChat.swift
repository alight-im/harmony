/// A conversation shown inside a project's navigation stack.
struct ProjectChat: Hashable {
  var conversation: String
  /// The project a new conversation is made in.
  var project: String
  /// Whether the conversation was just minted for a new chat.
  var isNew = false
}
