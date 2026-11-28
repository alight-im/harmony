/// A fact waiting to be folded into the profile, why it is worth keeping, and
/// the conversation it came from.
struct WaitingFact: Sendable {
  var text: String
  /// Empty when none was given.
  var reason: String
  /// The conversation the fact came from; nil when none did.
  var conversation: String?
}
