import Foundation
import HarmonyCore
import HarmonyUI
import SwiftUI

/// The block menu (PAPER.md, Editing): "Basic blocks" as a two-column grid
/// of tiles, and for a block's handle its actions, in a glass panel that
/// takes the keyboard's place.
struct PaperBlockMenu: View {
  let request: PaperBlockMenuRequest
  let document: PaperDocument
  let onChoose: (PageBlockKind) -> Void
  let onClose: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(request.mode == .insert ? "Basic blocks" : "Turn into")
          .font(.headline)
        Spacer()
        Button("Close", systemImage: "xmark", action: onClose)
          .labelStyle(.iconOnly)
          .buttonStyle(.plain)
          .foregroundStyle(.secondary)
          .keyboardShortcut(.cancelAction)
      }
      ScrollView {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
          ForEach(PageBlockKind.paperMenuOrder, id: \.self) { kind in
            Button {
              onChoose(kind)
            } label: {
              HStack(spacing: 10) {
                Image(systemName: kind.paperSymbol)
                  .frame(width: 28, height: 28)
                  .background(.background, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(kind.paperTitle).lineLimit(1)
                Spacer(minLength: 0)
              }
              .padding(10)
              .background(
                isCurrent(kind) ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
        }
        if request.mode == .block, let line = request.lineID {
          Text("Actions").font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
          VStack(spacing: 0) {
            PaperBlockActions(lineIDs: [line], document: document, onTurnInto: {})
              .buttonStyle(PaperMenuRowButtonStyle())
          }
        }
      }
      .frame(maxHeight: 300)
    }
    .padding(16)
    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    .padding(.horizontal, 12)
    .padding(.bottom, 8)
  }

  private func isCurrent(_ kind: PageBlockKind) -> Bool {
    guard request.mode != .insert, let line = request.lineID else { return false }
    return document.lines.first { $0.id == line }?.kind == kind
  }
}

/// A full-width row for the block menu's actions.
struct PaperMenuRowButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.vertical, 10)
      .padding(.horizontal, 8)
      .background(configuration.isPressed ? Color.primary.opacity(0.08) : .clear)
      .contentShape(Rectangle())
  }
}

/// The slash command's menu: the kinds that match what follows `/`, the
/// first one picked by Return (PAPER.md, Editing).
struct PaperSlashMenu: View {
  let choices: [PageBlockKind]
  let onChoose: (PageBlockKind) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if choices.isEmpty {
        Text("No matching blocks")
          .foregroundStyle(.secondary)
          .padding(12)
      }
      ForEach(Array(choices.prefix(6).enumerated()), id: \.element) { index, kind in
        Button {
          onChoose(kind)
        } label: {
          HStack(spacing: 10) {
            Image(systemName: kind.paperSymbol).frame(width: 24)
            Text(kind.paperTitle)
            Spacer()
            if index == 0 {
              Image(systemName: "return").font(.caption).foregroundStyle(.secondary)
            }
          }
          .padding(.horizontal, 14)
          .padding(.vertical, 9)
          .background(index == 0 ? Color.accentColor.opacity(0.14) : .clear)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
    }
    .frame(maxWidth: 320)
    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    .padding(.horizontal, 12)
    .padding(.bottom, 8)
  }
}
