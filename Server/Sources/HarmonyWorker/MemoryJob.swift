/// Work for the memory librarian, done one at a time in arrival order.
///
/// `work` names Work memory, the work profile and the work pages, as the
/// memory a job files into; the librarian keeps the two consistent
/// (docs/DATA.md, Work memory).
public enum MemoryJob: Sendable {
  /// Files what one finished exchange adds to memory: a Work conversation's
  /// into Work memory, with a short mention for the main memory when it
  /// matters outside Work.
  case mine(owner: String, conversation: String, exchange: String, work: Bool)
  /// Folds a fact, and why it is worth keeping, into the profile (the work
  /// profile when `work` is set); a burst of facts is folded at once.
  /// `conversation` is the one it came from.
  case remember(owner: String, fact: String, reason: String?, conversation: String?, work: Bool)
  /// Folds the facts waiting for `owner`'s profile (or work profile) into it.
  case fold(owner: String, work: Bool)
  /// Applies one correction or removal to the profile (or the work profile)
  /// and records it as its own history entry, then to the other one where it
  /// states the corrected claim; `conversation` is the one that asked.
  case revise(owner: String, instruction: String, conversation: String?, work: Bool)
  /// Rewrites the profile and the memory pages in the account's personality
  /// (docs/DATA.md, Personality).
  case revoice(owner: String)
}
