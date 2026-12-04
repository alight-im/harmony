import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// The composer's model chip: the model in effect, by name only (its
/// thinking level is chosen and shown in the picker). Tapping it opens
/// ``ModelPickerSheet``.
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
      Text(choice.modelName)
        .font(.body.weight(.medium))
        .lineLimit(1)
        .foregroundStyle(Color.alightLabel)
        .frame(minHeight: AlightMetrics.minimumTapTarget)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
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
