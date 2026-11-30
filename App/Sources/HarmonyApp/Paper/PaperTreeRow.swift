import HarmonyClient
import Foundation
import HarmonyCore
import SwiftUI

/// One page in Home's tree, favorites or recents: its icon (when it has
/// one), title and, at the trailing edge, its disclosure (only when it has
/// pages inside);
/// tap opens it, its context menu changes it, and another page dropped on
/// it moves inside it (PAPER.md, Home; Reordering pages).
struct PaperTreeRow: View {
  let page: PageRecord
  let depth: Int
  let library: PaperLibrary
  let navigation: PaperNavigation
  /// Whether the row expands to show the pages inside (not in Favorites).
  let showsDisclosure: Bool
  let onAction: (PaperPageAction) -> Void
  @State private var isTargeted = false

  var body: some View {
    HStack(spacing: 8) {
      Button {
        navigation.open(page.page)
      } label: {
        HStack(spacing: 8) {
          PaperPageIcon(icon: page.icon)
          Text(page.title)
            .lineLimit(1)
            .foregroundStyle(.primary)
          Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      // The disclosure sits at the trailing edge, as in the system's
      // outline lists, so a top-level page lines up with Recents and the
      // title instead of leaving room for a chevron it may not have.
      if showsDisclosure, library.hasChildren(page.page) {
        Button {
          withAnimation(.snappy) {
            if isExpanded { navigation.expanded.remove(page.page) } else { navigation.expanded.insert(page.page) }
          }
        } label: {
          Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .rotationEffect(.degrees(isExpanded ? 90 : 0))
            .foregroundStyle(.tertiary)
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isExpanded ? "Collapse" : "Expand")
      }
    }
    .padding(.leading, CGFloat(depth) * 16)
    .listRowBackground(rowBackground)
    .draggable(PaperDragItem.page(page.page)) {
      Label(page.title, systemImage: "doc.text").padding(8)
    }
    .dropDestination(for: String.self) { items, _ in
      guard let id = items.compactMap(PaperDragItem.pageID(in:)).first, id != page.page else { return false }
      Task { await library.move(id, inside: page.page) }
      navigation.expanded.insert(page.page)
      return true
    } isTargeted: { isTargeted = $0 }
    .contextMenu { menu }
  }

  private var isExpanded: Bool { navigation.expanded.contains(page.page) }

  @ViewBuilder
  private var rowBackground: some View {
    if isTargeted {
      Color.accentColor.opacity(0.2)
    } else if !navigation.isCompact, navigation.selection == page.page {
      Color.accentColor.opacity(0.12)
    }
  }

  @ViewBuilder
  private var menu: some View {
    Button("Open", systemImage: "arrow.up.forward.square") { navigation.open(page.page) }
    Button("Add Page Inside", systemImage: "plus") {
      Task {
        guard let id = await library.createPage(parent: page.page) else { return }
        navigation.expanded.insert(page.page)
        navigation.open(id)
      }
    }
    Button(
      library.isFavorite(page.page) ? "Remove from Favorites" : "Add to Favorites",
      systemImage: library.isFavorite(page.page) ? "star.slash" : "star"
    ) { library.toggleFavorite(page.page) }
    Divider()
    Button("Rename", systemImage: "pencil") { onAction(PaperPageAction(kind: .rename, page: page)) }
    Button("Change Icon", systemImage: "face.smiling") { onAction(PaperPageAction(kind: .icon, page: page)) }
    Button("Duplicate", systemImage: "plus.square.on.square") {
      Task { _ = await library.duplicate(page) }
    }
    Button("Move To…", systemImage: "arrow.right.doc.on.clipboard") { onAction(PaperPageAction(kind: .move, page: page)) }
    Divider()
    Button("Delete", systemImage: "trash", role: .destructive) { onAction(PaperPageAction(kind: .delete, page: page)) }
  }
}
