import Foundation
import HarmonyCore
/// A slash command being typed in a text block (PAPER.md, Editing): the
/// block and what follows its `/`, which filters the block menu.
struct PaperSlashQuery: Equatable, Sendable {
  var lineID: String
  var query: String
}
