import Foundation
import HarmonyCore
import SwiftUI

/// The actions on blocks, as menu items (PAPER.md, Selecting and moving
/// blocks): turn into, duplicate, move, indent, copy and delete.
struct PaperBlockActions: View {
  let lineIDs: Set<String>
  let document: PaperDocument
  let onTurnInto: () -> Void

  var body: some View {
    Button("Turn Into…", systemImage: "arrow.triangle.2.circlepath", action: onTurnInto)
    Button("Duplicate", systemImage: "plus.square.on.square") { document.duplicate(lineIDs) }
    if lineIDs.count == 1, let line = lineIDs.first {
      Button("Move Up", systemImage: "arrow.up") { document.moveUp(line) }
      Button("Move Down", systemImage: "arrow.down") { document.moveDown(line) }
    }
    Button("Indent", systemImage: "increase.indent") { document.indent(lineIDs) }
    Button("Outdent", systemImage: "decrease.indent") { document.outdent(lineIDs) }
    Button("Copy as Markdown", systemImage: "doc.on.doc") {
      MessageClipboard.copy(document.markdown(of: lineIDs) { document.library.page($0)?.title })
    }
    Divider()
    Button("Delete", systemImage: "trash", role: .destructive) { document.delete(lineIDs) }
      .tint(.red)
  }
}
