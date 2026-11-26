import HarmonyClient
import HarmonyCore
import SwiftUI

/// The open conversation's toolbar menu: the conversation's title, then every
/// action on it. Deleting it goes back to a new chat.
struct ChatOptionsMenu: View {
  var conversation: ConversationRecord
  @Environment(AppModel.self) private var app
  @State private var prompt: ConversationPrompt?

  var body: some View {
    Menu {
      Section(conversation.title) {
        ConversationMenuItems(conversation: conversation, prompt: $prompt)
      }
    } label: {
      Label("Chat options", systemImage: "ellipsis")
    }
    .conversationPrompts(for: conversation, prompt: $prompt) {
      app.startNewConversation()
    }
  }
}
