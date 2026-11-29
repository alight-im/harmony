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
}
