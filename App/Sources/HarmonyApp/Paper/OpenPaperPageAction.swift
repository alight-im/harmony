import HarmonyClient
import HarmonyCore
import SwiftUI

/// Opens a page from a page card (PAPER.md, Pages in chats): a chat puts it
/// in its Paper sheet; elsewhere the card opens the page in Paper on the
/// main surface.
struct OpenPaperPageAction {
  private let action: @MainActor (String) -> Void

  init(_ action: @escaping @MainActor (String) -> Void) { self.action = action }

  /// Opens `page`.
  @MainActor
  func callAsFunction(_ page: String) { action(page) }
}

extension EnvironmentValues {
  /// How a page card opens its page; nil opens it in Paper on the main
  /// surface.
  @Entry var openPaperPage: OpenPaperPageAction?
}

extension AppModel {
  /// Shows `page` in Paper on the main surface, its ancestors under it on
  /// the stack.
  func openPaperPage(_ page: String) {
    paperNavigation.show(page, ancestors: paper.ancestors(of: page).map(\.page))
    route = .paper
  }
}
