import Foundation
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// The glass bar while blocks are selected (PAPER.md, Selecting and moving
/// blocks): turn into, duplicate, indent, outdent, copy, delete and done.
struct PaperSelectionBar: View {
  let document: PaperDocument

  var body: some View {
    let selected = document.selection
    GlassEffectContainer(spacing: 10) {
      HStack(spacing: 4) {
        Menu {
          ForEach(PageBlockKind.paperMenuOrder.filter { $0 != .page }, id: \.self) { kind in
            Button(kind.paperTitle, systemImage: kind.paperSymbol) { document.turn(selected, into: kind) }
          }
        } label: {
          icon("arrow.triangle.2.circlepath")
        }
        .accessibilityLabel("Turn into")
        button("Duplicate", "plus.square.on.square") { document.duplicate(selected) }
        button("Indent", "increase.indent") { document.indent(selected) }
        button("Outdent", "decrease.indent") { document.outdent(selected) }
        button("Copy", "doc.on.doc") {
          MessageClipboard.copy(document.markdown(of: selected) { document.library.page($0)?.title })
        }
        Button(role: .destructive) { document.delete(selected) } label: {
          icon("trash").foregroundStyle(.red)
        }
        .accessibilityLabel("Delete")
        Divider().frame(height: 24)
        Button("Done") { document.isSelecting = false }
          .font(.body.weight(.semibold))
          .padding(.horizontal, 12)
      }
      .disabled(selected.isEmpty)
      .padding(.horizontal, 8)
      .frame(height: 52)
      .buttonStyle(.plain)
      .alightSurface(.glass, in: Capsule())
    }
    .padding(.bottom, 8)
  }

  private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { icon(symbol) }.accessibilityLabel(title)
  }

  private func icon(_ symbol: String) -> some View {
    Image(systemName: symbol)
      .font(.body.weight(.medium))
      .frame(width: 40, height: 40)
      .contentShape(Rectangle())
  }
}
