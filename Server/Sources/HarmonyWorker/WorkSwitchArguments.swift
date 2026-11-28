/// `harmony-work-switch`: a reply's `switch_to_work` call switches its chat
/// to Work (docs/DATA.md, Where a conversation works).
struct WorkSwitchArguments: Codable, Sendable {
  var owner: String
  var conversation: String
  /// The reply that called the tool; the switch follows it.
  var reply: String
  /// Why the model switched, in one line the person sees.
  var reason: String
  var at: Int64
}
