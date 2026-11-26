/// A page pushed from the activity list, by what it shows rather than its
/// position, so it survives the list changing under it.
enum MessageActivityPage: Hashable {
  /// The thought process.
  case thinking
  /// One tool call, by its call id.
  case call(String)
}
