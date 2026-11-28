import Foundation
import HarmonyCore
import HarmonyUI
import SwiftUI

/// The glass capsule over the keyboard while a block is edited (PAPER.md,
/// Editing), in two modes: actions, and formatting from **Aa**.
struct PaperKeyboardToolbar: View {
  let document: PaperDocument
  let onAskAI: () -> Void
  let onMenu: (PaperBlockMenuRequest) -> Void
  let onLink: () -> Void
  let onMention: () -> Void
  let onOpenPage: (String) -> Void
  @State private var isFormatting = false

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 2) {
        if isFormatting { formatting } else { actions }
      }
      .padding(.horizontal, 8)
      .frame(height: 48)
    }
    .scrollIndicators(.hidden)
    .fixedSize(horizontal: false, vertical: true)
    .glassEffect(.regular, in: Capsule())
    .padding(.horizontal, 12)
    .padding(.bottom, 6)
    .animation(.snappy, value: isFormatting)
  }

  @ViewBuilder
  private var actions: some View {
    let line = document.focusedLineID
    tool("Ask AI", "sparkles", action: onAskAI)
    tool("Add block", "plus") { onMenu(PaperBlockMenuRequest(lineID: line, mode: .insert)) }
    tool("Formatting", "textformat") { isFormatting = true }
    tool("Turn into", "arrow.triangle.2.circlepath") {
      onMenu(PaperBlockMenuRequest(lineID: line, mode: .turnInto))
    }
    tool("Indent", "increase.indent") { if let line { document.indent([line]) } }
    tool("Outdent", "decrease.indent") { if let line { document.outdent([line]) } }
    tool("Mention a page", "at", action: onMention)
    tool("Undo", "arrow.uturn.backward", action: document.undo)
      .disabled(!document.canUndo)
    if let page = document.mentionUnderCursor {
      Button {
        onOpenPage(page)
      } label: {
        Label("Open", systemImage: "arrow.up.forward.square")
          .font(.subheadline.weight(.semibold))
          .padding(.horizontal, 10)
          .frame(height: 36)
      }
      .buttonStyle(.plain)
    }
    tool("Dismiss keyboard", "keyboard.chevron.compact.down", action: document.endEditing)
  }

  @ViewBuilder
  private var formatting: some View {
    tool("Back to actions", "chevron.backward.2") { isFormatting = false }
    ForEach(PaperTextStyle.allCases.filter { $0 != .link }, id: \.self) { style in
      tool(style.title, style.systemImage, isOn: document.selectionStyles.contains(style)) {
        document.activeEditor?.apply(style)
      }
    }
    tool("Link", "link", isOn: document.selectionStyles.contains(.link), action: onLink)
    tool("Dismiss keyboard", "keyboard.chevron.compact.down", action: document.endEditing)
  }

  private func tool(_ title: String, _ symbol: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.body.weight(.medium))
        .frame(width: 40, height: 36)
        .background(isOn ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}
