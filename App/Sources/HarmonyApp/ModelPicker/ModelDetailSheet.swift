import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// Adds a model to the favorites or edits its favorite: a subtitle and the
/// default thinking level; or uses the model once.
struct ModelDetailSheet: View {
  let model: ConversationModel
  let target: ModelEditTarget
  var onDismiss: () -> Void
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  @Environment(\.submitFavorite) private var submitFavorite
  @State private var subtitle: String
  @State private var selectedLevel: String

  private var isEditing: Bool { target.existing != nil }
  private var choice: ModelChoice { ModelChoice(conversation: model, app: app) }

  /// The thinking options of the model: exactly the catalog's, in order, or
  /// just `instant` when it lists none.
  private var variants: [ThinkingLevel] {
    target.model.reasoningEfforts.isEmpty
      ? [ThinkingLevel("instant")] : target.model.reasoningEfforts.map(ThinkingLevel.init)
  }

  init(model: ConversationModel, target: ModelEditTarget, onDismiss: @escaping () -> Void) {
    self.model = model
    self.target = target
    self.onDismiss = onDismiss
    _subtitle = State(initialValue: target.existing?.subtitle ?? "")
    _selectedLevel = State(
      initialValue: target.existing?.thinking ?? target.model.reasoningEfforts.first ?? "instant")
  }

  var body: some View {
    NavigationStack {
      SheetForm {
        Section("Model") {
          Text(target.model.displayName)
            .font(.headline)
        }

        Section {
          TextField("Subtitle (optional)", text: $subtitle)
        } header: {
          Text("Subtitle")
        } footer: {
          Text("A short description to help identify this preset.")
        }

        Section("Default Thinking Effort") {
          ForEach(variants) { variant in
            Button {
              selectedLevel = variant.id
            } label: {
              HStack {
                VStack(alignment: .leading, spacing: 2) {
                  Text(variant.displayName)
                    .foregroundStyle(.primary)
                  if let sub = variant.subtitle {
                    Text(sub)
                      .font(.caption)
                      .foregroundStyle(.tertiary)
                  }
                }
                Spacer()
                if selectedLevel == variant.id {
                  Image(systemName: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                }
              }
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
        }

        Section {
          Button("Use Once") {
            choice.select(target.route, thinking: selectedLevel)
            onDismiss()
            dismiss()
          }

          if isEditing {
            Button(role: .destructive) {
              submitFavorite(FavoriteAction(.remove(target.route)))
              onDismiss()
              dismiss()
            } label: {
              Label("Remove from Favorites", systemImage: "trash").foregroundStyle(.red)
            }
          }
        }
      }
      .navigationTitle(isEditing ? "Edit Favorite" : "Add Favorite")
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button(isEditing ? "Update" : "Save", action: save)
        }
      }
    }
  }

  /// Saves the favorite. A new favorite is also chosen; an edited one applies
  /// its new level right away when its model is the one in use.
  private func save() {
    submitFavorite(
      FavoriteAction(.save(target.route, thinking: selectedLevel, subtitle: subtitle.isEmpty ? nil : subtitle)))
    let current = choice
    if !isEditing || (current.selection.route?.v2 == target.route.v2 && current.effectiveThinking != selectedLevel) {
      current.select(target.route, thinking: selectedLevel)
    }
    onDismiss()
    dismiss()
  }
}
