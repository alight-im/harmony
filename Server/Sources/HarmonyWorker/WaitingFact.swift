/// A fact waiting to be folded into the profile, and why it is worth keeping.
struct WaitingFact: Sendable {
  var text: String
  /// Empty when none was given.
  var reason: String
}
