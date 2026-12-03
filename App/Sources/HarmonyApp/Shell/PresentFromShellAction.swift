import SwiftUI

/// Asks the shell to show a ``ShellPresentation`` from its root, over the
/// whole window. Views inside the sidebar use it instead of their own
/// `.sheet`, `.fullScreenCover` or `.alert`.
struct PresentFromShellAction {
  private let action: @MainActor (ShellPresentation) -> Void

  /// An action that shows nothing, outside a shell.
  static let none = PresentFromShellAction { _ in }

  init(_ action: @escaping @MainActor (ShellPresentation) -> Void) { self.action = action }

  /// Shows `presentation` over the window.
  @MainActor
  func callAsFunction(_ presentation: ShellPresentation) { action(presentation) }
}

extension EnvironmentValues {
  /// Shows a ``ShellPresentation`` from the shell's root.
  @Entry var presentFromShell = PresentFromShellAction.none
}
