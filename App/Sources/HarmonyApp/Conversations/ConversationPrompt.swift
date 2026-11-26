/// A conversation action that asks something first: a new title, the
/// project to move to, or confirmation before deleting.
enum ConversationPrompt: Hashable, Identifiable {
  case rename
  case move
  case delete

  var id: Self { self }
}
