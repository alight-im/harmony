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
  /// The same history backs a phone stack and a regular-width detail column.
  var path: [String] = []
  /// The page shown beside Home, in a regular width.
  var selection: String? { path.last }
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
    }
  }

  /// The page on screen.
  var current: String? { path.last }

  /// Shows `page`, scrolled to `block` when given.
  func open(_ page: String, block: String? = nil) {
    revealBlock = block
    isSearching = false
    if path.last != page { path.append(page) }
  }

  /// Shows `page` with `ancestors` under it on the stack, as a breadcrumb or
  /// a chat's sheet opens it.
  func show(_ page: String, ancestors: [String]) {
    revealBlock = nil
    path = ancestors + [page]
  }

  /// Keeps the stack and the selection showing the same page when the
  /// width changes.
  func adapt(toCompact compact: Bool) {
    isCompact = compact
  }

  // Back can finish before the server acknowledges an edit. Reopening
  // the page in this stack must continue editing the same document.
  @ObservationIgnored private var pending: [String: PaperDocument] = [:]

  func document(for page: PageRecord, library: PaperLibrary) -> PaperDocument {
    if let document = pending[page.page], document.library === library, document.stored.owner == page.owner {
      return document
    }
    return PaperDocument(page: page, library: library)
  }

  func saveOnExit(_ document: PaperDocument) {
    let id = document.pageID
    guard !document.isDeleted, document.isDirty else {
      if pending[id] === document { pending.removeValue(forKey: id) }
      return
    }
    pending[id] = document
    Task {
      await document.save()
      guard pending[id] === document else { return }
      if !document.isDirty || document.isDeleted {
        pending.removeValue(forKey: id)
      } else if let failure = document.failure {
        document.library.failure = "Couldn’t save the page: \(failure)"
      }
    }
  }

  /// Forgets a page that was deleted.
  func forget(_ page: String) {
    path.removeAll { $0 == page }
    pending.removeValue(forKey: page)
  }
}
