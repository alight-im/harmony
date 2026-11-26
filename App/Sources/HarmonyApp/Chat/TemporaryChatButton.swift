import HarmonyClient
import HarmonyCore
import SwiftUI

/// The chat toolbar's trailing item. On the new-chat screen it turns
/// temporary chats on and off; in a temporary conversation it offers to save
/// it, or to start a new one. A toolbar item, so the system draws its glass.
struct TemporaryChatButton: View {
  let model: ConversationModel
  @Environment(AppModel.self) private var app

  var body: some View {
    if model.conversation == nil {
      Button {
        app.newTemporary = app.newTemporary == nil ? .personalized : nil
        Haptics.tap(.medium)
      } label: {
        glyph(isOn: app.newTemporary != nil)
      }
      .accessibilityLabel(app.newTemporary == nil ? "Start a temporary chat" : "Stop temporary chat")
    } else if model.conversation?.temporary != nil {
      Menu {
        Button("Save this chat", systemImage: "bookmark") {
          Haptics.tap(.medium)
          Task { await model.keep() }
        }
        Button("New chat", systemImage: "square.and.pencil") { app.startNewConversation() }
      } label: {
        glyph(isOn: true)
      }
      .accessibilityLabel("Temporary chat")
    }
  }

  private func glyph(isOn: Bool) -> some View {
    TemporaryChatGlyph(isOn: isOn)
      .foregroundStyle(isOn ? .primary : .secondary)
  }
}
