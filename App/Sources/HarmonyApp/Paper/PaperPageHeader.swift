import HarmonyClient
import Foundation
import HarmonyCore
import SwiftUI

/// The top of a page: breadcrumbs, the large icon when it has one, and the
/// title, edited in place, as Notes sets its first line (PAPER.md, A page).
/// A page without an icon shows no placeholder: Change Icon is in the "…"
/// menu.
struct PaperPageHeader: View {
  let document: PaperDocument
  let navigation: PaperNavigation
  let onChangeIcon: () -> Void
  @FocusState private var isTitleFocused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      breadcrumbs
      if document.icon != nil {
        Button(action: onChangeIcon) {
          PaperPageIcon(icon: document.icon, size: 52)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Change icon")
      }

      TextField("Untitled", text: titleBinding, axis: .vertical)
        .font(.largeTitle.bold())
        .textFieldStyle(.plain)
        .focused($isTitleFocused)
        .onChange(of: isTitleFocused) { _, focused in
          document.isTitleFocused = focused
          if focused { document.focusedLineID = nil }
        }
        // Done in the navigation bar takes the keyboard from the title too.
        .onChange(of: document.isTitleFocused) { _, focused in
          if !focused { isTitleFocused = false }
        }
        .onChange(of: document.focusRequest) { _, request in
          if request?.target == .title { isTitleFocused = true }
        }
    }
    .padding(.top, 8)
    .padding(.bottom, 12)
  }

  /// The title; Return in it moves to the first block.
  private var titleBinding: Binding<String> {
    Binding(
      get: { document.title },
      set: { newValue in
        if newValue.contains(where: \.isNewline) {
          document.setTitle(newValue.filter { !$0.isNewline })
          document.focusFirstBlock()
        } else {
          document.setTitle(newValue)
        }
      })
  }

  @ViewBuilder
  private var breadcrumbs: some View {
    let ancestors = document.library.ancestors(of: document.pageID)
    if !ancestors.isEmpty {
      ScrollView(.horizontal) {
        HStack(spacing: 4) {
          ForEach(ancestors) { page in
            Button {
              navigation.show(page.page, ancestors: document.library.ancestors(of: page.page).map(\.page))
            } label: {
              HStack(spacing: 4) {
                PaperPageIcon(icon: page.icon, size: 13)
                Text(page.title).lineLimit(1)
              }
            }
            .buttonStyle(.plain)
            Image(systemName: "chevron.compact.right").foregroundStyle(.tertiary)
          }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
      }
      .scrollIndicators(.hidden)
    }
  }
}
