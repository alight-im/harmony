import Foundation
import HarmonyCore
import Observation

/// Where one Paper is: the pages opened on its stack in a compact width,
/// the page beside Home in a regular one, the tree's expanded pages and a
/// block to scroll to (PAPER.md, Layout).
///
/// A chat keeps its own while it is on screen, so its sheet reopens where
/// it was (PAPER.md, Paper in chats).
@MainActor
@Observable
final class PaperNavigation {
  /// The pages pushed over Home, in a compact width.
  var path: [String] = []
  /// The page shown beside Home, in a regular width.
  var selection: String?
  /// Whether Paper shows one column.
  var isCompact = true
  /// The tree's expanded pages.
  var expanded: Set<String> = []
  /// A block the next shown page scrolls to, from a search result.
  var revealBlock: String?
  /// Whether search is showing.
  var isSearching = false

  init(page: String? = nil) {
    if let page {
      path = [page]
      selection = page
    }
  }

  /// The page on screen.
  var current: String? { isCompact ? path.last : selection }

  /// Shows `page`, scrolled to `block` when given.
  func open(_ page: String, block: String? = nil) {
    revealBlock = block
    isSearching = false
    if isCompact {
      if path.last != page { path.append(page) }
    } else {
      selection = page
    }
  }

  /// Shows `page` with `ancestors` under it on the stack, as a breadcrumb or
  /// a chat's sheet opens it.
  func show(_ page: String, ancestors: [String]) {
    revealBlock = nil
    path = ancestors + [page]
    selection = page
  }

  /// Back to Home.
  func goHome() {
    path = []
    selection = nil
  }

  /// Keeps the stack and the selection showing the same page when the
  /// width changes.
  func adapt(toCompact compact: Bool) {
    guard compact != isCompact else { return }
    if compact {
      path = selection.map { [$0] } ?? []
    } else {
      selection = path.last
    }
    isCompact = compact
  }

  /// Forgets a page that was deleted.
  func forget(_ page: String) {
    path.removeAll { $0 == page }
    if selection == page { selection = nil }
  }
}
