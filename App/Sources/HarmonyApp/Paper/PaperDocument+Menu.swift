import Foundation
import HarmonyCore

/// The block menu's choices, from **+**, turn into and slash commands
/// (PAPER.md, Editing).
extension PaperDocument {
  /// The kinds the slash command being typed finds, in menu order.
  var slashChoices: [PageBlockKind] {
    guard let slashQuery else { return [] }
    return PageBlockKind.paperMenuOrder.filter { $0.paperMatches(slashQuery.query) }
  }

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

  /// Return while a slash command is typed: its first choice.
  func chooseFirstSlashChoice() async {
    guard let slashQuery, let kind = slashChoices.first else {
      dismissSlashQuery()
      return
    }
    await choose(kind, at: slashQuery.lineID, turning: true)
  }
}
