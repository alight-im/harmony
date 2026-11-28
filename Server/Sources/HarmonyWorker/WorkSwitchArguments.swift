/// `harmony-work-switch`: a reply's `switch_to_work` call switches its chat
/// to Work (docs/DATA.md, Chats that switch to Work).
struct WorkSwitchArguments: Codable, Sendable {
  var owner: String
  var conversation: String
  /// The reply that called the tool; the switch follows it.
  var reply: String
  /// The Work folder's `path` the model named; nil for the default.
  var folder: String?
  /// Why the model switched, in one line the person sees.
  var reason: String
  var at: Int64
}
