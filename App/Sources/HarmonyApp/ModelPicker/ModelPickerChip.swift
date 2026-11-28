import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// The composer's model chip: the model in effect and its thinking level.
/// Tapping it opens ``ModelPickerSheet``.
///
/// It also saves the favorite changes the picker sheets ask for, since the
/// sheets are dismissed before a save finishes.
struct ModelPickerChip: View {
  let model: ConversationModel
  /// The composer's editor: it gives up the keyboard while the picker is
  /// up, so the keyboard never shows over the sheet, and takes it back
  /// after when it had it.
  var editor: ComposerEditorProxy?
  @Environment(AppModel.self) private var app
  @State private var showPicker = false
  @State private var wasEditing = false
  @State private var favoriteAction: FavoriteAction?
  /// The picker's last measured height, so it opens straight at it.
  @State private var pickerHeight: CGFloat?

  var body: some View {
    let choice = ModelChoice(conversation: model, app: app)
    Button {
      wasEditing = editor?.isEditing ?? false
      editor?.blur()
      showPicker = true
    } label: {
      HStack(alignment: .lastTextBaseline, spacing: 5) {
        Text(choice.modelName)
          .font(.subheadline.weight(.medium))
          .foregroundStyle(Color.harmonySurfaceForeground)
        if let effort = choice.chipEffortLabel {
          Text(effort)
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
      }
      .frame(height: 38)
      .padding(.horizontal, 4)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Model: \(choice.modelName)")
    .sheet(isPresented: $showPicker, onDismiss: {
      if wasEditing { editor?.focus() }
      wasEditing = false
    }) {
      ModelPickerSheet(model: model, contentHeight: $pickerHeight)
        .environment(\.submitFavorite, SubmitFavoriteAction { favoriteAction = $0 })
    }
    .task(id: favoriteAction) {
      guard let favoriteAction else { return }
      await favoriteAction.apply(to: app.preferences)
    }
  }
}
