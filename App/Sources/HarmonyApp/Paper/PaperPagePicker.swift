import Foundation
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// Picks a page from the account's tree, searchable by title: where to
/// move a page (with "Top level"), or which page to mention (PAPER.md,
/// Reordering pages; Editing).
struct PaperPagePicker: View {
  enum Purpose {
    /// Moving a page: the page itself and the pages inside it are not offered.
    case move(String)
    case mention
  }

  let purpose: Purpose
  let library: PaperLibrary
  /// The page picked; nil for the top level.
  let onPick: (PageRecord?) -> Void
  @State private var query = ""
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      SheetList {
        if case .move = purpose, query.isEmpty {
          Button {
            pick(nil)
          } label: {
            Label("Top level", systemImage: "arrow.up.to.line")
          }
        }
        ForEach(rows, id: \.page.page) { row in
          Button {
            pick(row.page)
          } label: {
            HStack(spacing: 8) {
              PaperPageIcon(icon: row.page.icon)
              Text(row.page.title).lineLimit(1)
            }
            .padding(.leading, query.isEmpty ? CGFloat(row.depth) * 16 : 0)
          }
          .foregroundStyle(.primary)
        }
      }
      .searchable(text: $query, prompt: "Search pages")
      .navigationTitle(title)
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      }
    }
    .presentationDetents([.medium, .large])
  }

  private var title: String {
    switch purpose {
    case .move: "Move To"
    case .mention: "Mention a Page"
    }
  }

  /// The tree in order with each page's depth, without the excluded pages;
  /// while searching, the pages whose title matches.
  private var rows: [(page: PageRecord, depth: Int)] {
    let excluded: Set<String> =
      switch purpose {
      case .move(let page): library.subtree(of: page)
      case .mention: []
      }
    var rows: [(page: PageRecord, depth: Int)] = []
    func walk(_ parent: String?, depth: Int) {
      for page in library.children(of: parent) where !excluded.contains(page.page) {
        rows.append((page, depth))
        walk(page.page, depth: depth + 1)
      }
    }
    walk(nil, depth: 0)
    let trimmed = query.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return rows }
    return rows.filter { $0.page.title.localizedStandardContains(trimmed) }
  }

  private func pick(_ page: PageRecord?) {
    onPick(page)
    dismiss()
  }
}
