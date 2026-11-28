import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// The catalog's vendors this account can use, searchable; a vendor opens a
/// sheet of its models. A plain system `List`.
struct MoreModelsView: View {
  let model: ConversationModel
  var onDone: () -> Void
  @Environment(AppModel.self) private var app
  @State private var searchText = ""
  @State private var tappedGroup: ModelGroup?

  private var groups: [ModelGroup] { ModelGroup.make(from: app.usableProviders) }

  var body: some View {
    List {
      if groups.isEmpty {
        if app.catalog.isSynced {
          ContentUnavailableView("No Models Available", systemImage: "cpu")
        } else {
          ProgressView("Loading models").frame(maxWidth: .infinity)
        }
      } else {
        let shown = ModelGroup.filter(groups, matching: searchText)
        if shown.isEmpty {
          ContentUnavailableView.search(text: searchText)
        }
        ForEach(shown) { group in
          Button {
            tappedGroup = group
          } label: {
            HStack(spacing: 12) {
              ModelIcon(label: group.label, size: 28)
              Text(group.label).foregroundStyle(.primary)
              Spacer(minLength: 8)
              Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
          }
          .tint(.primary)
        }
      }
    }
    .searchable(text: $searchText, prompt: "Search models")
    .navigationTitle("Providers")
    .sheetPage()
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .sheet(item: $tappedGroup) { group in
      ModelGroupSheet(model: model, group: group, onDone: onDone)
    }
  }
}
