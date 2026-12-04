import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// One vendor's models, in a sheet. Choosing one opens its favorite and
/// thinking level sheet; a long press adds, edits or removes its favorite.
struct ModelGroupSheet: View {
  let model: ConversationModel
  let group: ModelGroup
  var onDone: () -> Void
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  @Environment(\.submitFavorite) private var submitFavorite
  @State private var searchText = ""
  @State private var tapped: ModelEditTarget?

  var body: some View {
    NavigationStack {
      SheetList {
          ForEach(group.entries.filter { $0.matches(searchText) }) { entry in
            Button {
              tapped = target(for: entry)
            } label: {
              HStack(spacing: 12) {
                Text(entry.model.displayName)
                  .foregroundStyle(.primary)
                Spacer(minLength: 8)
                if favorite(for: entry) != nil {
                  Image(systemName: "star.fill")
                    .font(.caption)
                    .foregroundStyle(.yellow)
                    .accessibilityLabel("Favorite")
                }
              }
              .contentShape(Rectangle())
            }
            .tint(.primary)
            .contextMenu {
              if favorite(for: entry) != nil {
                Button {
                  tapped = target(for: entry)
                } label: {
                  Label("Edit Favorite", systemImage: "star")
                }
                Button(role: .destructive) {
                  submitFavorite(FavoriteAction(.remove(entry.route)))
                } label: {
                  Label("Remove from Favorites", systemImage: "trash").foregroundStyle(.red)
                }
              } else {
                Button {
                  tapped = target(for: entry)
                } label: {
                  Label("Add to Favorites", systemImage: "star")
                }
              }
            }
          }
      }
      .searchable(text: $searchText, prompt: "Search")
      .navigationTitle(group.label)
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
    .presentationDetents([.medium, .large])
    .sheet(item: $tapped) { target in
      ModelDetailSheet(model: model, target: target, onDismiss: onDone)
    }
  }

  private func favorite(for entry: ModelGroup.Entry) -> FavoriteModel? {
    app.preferences.favorites.first { $0.route.v2 == entry.route.v2 }
  }

  private func target(for entry: ModelGroup.Entry) -> ModelEditTarget {
    ModelEditTarget(route: entry.route, model: entry.model, existing: favorite(for: entry))
  }
}
