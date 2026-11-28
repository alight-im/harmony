import Observation

/// Whether the floating add menu is up. The composer's + hides while it is:
/// the menu draws its own + that rides out under the glass and comes back
/// (``FloatingAddMenuRoot``), so there is never a second one left behind.
@MainActor
@Observable
final class AddMenuPresence {
  static let shared = AddMenuPresence()

  /// True from the moment the menu opens until it has closed.
  var isOpen = false
}
