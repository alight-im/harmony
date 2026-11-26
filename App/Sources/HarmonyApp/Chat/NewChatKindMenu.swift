import HarmonyCore
import SwiftUI

/// The new-chat page's title: a menu that picks what the next conversation
/// is, a chat or Work. It only decides how the conversation is created;
/// every conversation still lists together in the sidebar.
struct NewChatKindMenu: View {
  @Environment(AppModel.self) private var app

  var body: some View {
    @Bindable var app = app
    Menu {
      Picker("New conversation", selection: $app.newChatKind) {
        Label("Chat", systemImage: "bubble.left.and.bubble.right").tag(ConversationKind.chat)
        Label("Work", systemImage: "hammer").tag(ConversationKind.work)
      }
      .pickerStyle(.inline)
    } label: {
      HStack(spacing: 8) {
        Text(title)
          .font(.system(size: 17, weight: .semibold))
        Image(systemName: "chevron.down")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(.secondary)
      }
      .foregroundStyle(.primary)
    }
    .accessibilityLabel("\(title), new conversation kind")
  }

  private var title: String { app.newChatKind == .work ? "Work" : "Chat" }
}
