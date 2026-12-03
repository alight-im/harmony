import HarmonyClient
import Foundation
import HarmonyCore

/// The block menu's choices, from the keyboard toolbar's **+** and turn
/// into (PAPER.md, Editing).
extension PaperDocument {
  /// Carries out a block menu choice at `lineID`: Page makes a child page
  /// "Untitled" and links it; any other kind turns or adds a block.
  func choose(_ kind: PageBlockKind, at lineID: String?, turning: Bool) async {
    if kind == .page {
      guard let child = await library.createPage(parent: pageID) else { return }
      insertPageLink(to: child, at: lineID)
    } else {
      place(kind, at: lineID, turning: turning)
    }
  }

  /// Makes "Untitled" inside this page and links it after the last block,
  /// as Notion's Add page inside does (PAPER.md, Pages inside pages);
  /// answers the new page's id, or nil when it was refused.
  func addPageInside() async -> String? {
    guard let child = await library.createPage(parent: pageID) else { return nil }
    insertPageLink(to: child, at: lines.last?.id)
    return child
  }
}
