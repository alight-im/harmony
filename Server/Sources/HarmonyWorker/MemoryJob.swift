/// Work for the memory librarian, done one at a time in arrival order.
public enum MemoryJob: Sendable {
  /// Files what one finished exchange adds to memory.
  case mine(owner: String, conversation: String, exchange: String)
  /// Folds a fact, and why it is worth keeping, into the profile; a burst
  /// of facts is folded at once.
  case remember(owner: String, fact: String, reason: String?)
  /// Folds the facts waiting for `owner` into the profile.
  case fold(owner: String)
  /// Applies one correction or removal and records it as its own history entry.
  case revise(owner: String, instruction: String)
  /// Rewrites the profile and the memory pages in the account's personality
  /// (docs/DATA.md, Personality).
  case revoice(owner: String)
}
