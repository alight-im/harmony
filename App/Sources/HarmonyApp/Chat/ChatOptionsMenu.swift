import HarmonyClient
import HarmonyCore
import SwiftUI

/// The open conversation's toolbar menu: the conversation's title, then every
/// action on it. Deleting it goes back to a new chat.
struct ChatOptionsMenu: View {
  var conversation: ConversationRecord
  /// The conversation's model when it offers experimental bash mode
  /// (docs/BASH_MODE.md): a Work conversation on a plan with machines.
  var bashMode: ConversationModel? = nil
  @Environment(AppModel.self) private var app
  @State private var prompt: ConversationPrompt?

  var body: some View {
    Menu {
      Section(conversation.title) {
        ConversationMenuItems(conversation: conversation, prompt: $prompt)
      }
      if let bashMode {
        Section {
          Toggle(
            isOn: Binding(get: { bashMode.bashMode }, set: { bashMode.chooseBashMode($0) })
          ) {
            Label("Bash Mode", systemImage: "terminal")
          }
          .help("Experimental bash mode: commands run on this session's chosen computer.")
        }
      }
    } label: {
      Label("Chat options", systemImage: "ellipsis")
    }
    .conversationPrompts(for: conversation, prompt: $prompt) {
      app.startNewConversation()
    }
  }
}
