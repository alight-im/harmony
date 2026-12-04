import HarmonyClient
import Foundation
import HarmonyCore
import SwiftUI

/// Editable title and icon, with breadcrumbs for nested pages.
struct PaperPageHeader: View {
  let document: PaperDocument
  let navigation: PaperNavigation
  let onChangeIcon: () -> Void
  @FocusState private var isTitleFocused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      breadcrumbs
      HStack(alignment: .firstTextBaseline, spacing: 5) {
        Button(action: onChangeIcon) {
          if document.icon != nil {
            PaperPageIcon(icon: document.icon, size: 28)
          } else {
            Image(systemName: "face.smiling.inverse").foregroundStyle(.secondary)
          }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Change icon")
        .padding(.leading, -12)

        TextField("Untitled page", text: titleBinding, axis: .vertical)
        .font(.title.bold())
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
    }
    .padding(.top, 8)
    .padding(.bottom, 12)
  }

  /// The title; Return in it moves to the first block.
  private var titleBinding: Binding<String> {
    Binding(
      get: { document.title == "Untitled" && document.stored.title == "Untitled" ? "" : document.title },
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
