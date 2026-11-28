import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// The thinking levels of the model in effect, with an on/off switch when it
/// can run both with and without reasoning. A plain system `List`.
struct EffortPickerView: View {
  let model: ConversationModel
  @Environment(AppModel.self) private var app
  @Environment(\.submitFavorite) private var submitFavorite

  private var choice: ModelChoice { ModelChoice(conversation: model, app: app) }
  private var levels: [ThinkingLevel] { choice.variants }
  /// A reasoning-only model has no "instant" and cannot be switched off.
  private var canToggle: Bool { levels.contains { $0.isInstant } && levels.contains { !$0.isInstant } }

  var body: some View {
    List {
      Section {
        ForEach(levels) { level in
          Button {
            set(level.id)
          } label: {
            HStack(spacing: 12) {
              VStack(alignment: .leading, spacing: 2) {
                Text(level.displayName).foregroundStyle(.primary)
                if let subtitle = level.subtitle {
                  Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
              }
              Spacer(minLength: 8)
              if choice.effectiveThinking == level.id {
                Image(systemName: "checkmark")
                  .font(.body.weight(.semibold))
                  .foregroundStyle(.tint)
                  .accessibilityLabel("Selected")
              }
            }
            .contentShape(Rectangle())
          }
          .tint(.primary)
        }
      }

      // Only offer the on/off toggle when the model can actually run both
      // ways: it has "Instant" and at least one reasoning tier.
      if canToggle {
        Section {
          Toggle(isOn: thinkingEnabled) {
            Text("Thinking")
            Text("Think longer for complex tasks")
          }
        }
      }
    }
    .navigationTitle("Effort")
    .sheetPage()
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }

  /// Sets the level for this conversation; the model's favorite follows, so
  /// the favorite always shows the level its model runs at.
  private func set(_ level: String) {
    choice.setThinking(level)
    if let favorite = choice.activeFavorite, favorite.thinking != level {
      submitFavorite(FavoriteAction(.save(favorite.route, thinking: level, subtitle: favorite.subtitle)))
    }
  }

  private var thinkingEnabled: Binding<Bool> {
    Binding {
      !choice.effectiveLevel.isInstant
    } set: { enabled in
      if enabled {
        if let target = levels.first(where: { !$0.isInstant }) ?? levels.first { set(target.id) }
      } else {
        set("instant")
      }
    }
  }
}
