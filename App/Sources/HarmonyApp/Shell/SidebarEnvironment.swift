import SwiftUI

/// Opens the sidebar on a phone. Screens put it behind their menu button;
/// it does nothing where the sidebar is always shown.
struct OpenSidebarAction {
  private let action: @MainActor () -> Void

  /// An action that does nothing.
  static let none = OpenSidebarAction {}

  init(_ action: @escaping @MainActor () -> Void) { self.action = action }

  /// Opens the sidebar.
  @MainActor
  func callAsFunction() { action() }
}

extension EnvironmentValues {
  /// Opens the sidebar on a phone.
  @Entry var openSidebar = OpenSidebarAction.none
  /// Whether the keyboard is held as a snapshot while the sidebar is open.
  /// Composers stay where they are meanwhile instead of following the
  /// transparent keyboard, which may stop counting for layout.
  @Entry var isKeyboardHeld = false
}
