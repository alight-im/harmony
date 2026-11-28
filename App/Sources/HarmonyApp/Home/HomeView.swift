import HarmonyClient
import HarmonyCore
import SwiftUI

/// The new-chat screen (pre-KLF's home): the time-of-day greeting above the
/// docked composer. It is a conversation that does not exist yet, so it
/// shows ``ChatScreen`` for a fresh id, in no project; the chat
/// screen draws the greeting and composer and the conversation becomes real
/// with its first message, without the screen being swapped under the send.
struct HomeView: View {
  @Environment(AppModel.self) private var model
  /// The id of the conversation this visit starts, made once per visit.
  @State private var conversation = ""
  @State private var visit = -1

  var body: some View {
    Group {
      if !conversation.isEmpty {
        // On touch devices the new-chat screen is the Chat tab's (new Work
        // chats start from the Work list's composer), so it is always Chat.
        ChatScreen(conversation: conversation, isNew: true, pinnedKind: Platform.isTouchDevice ? .chat : nil)
      } else {
        ChatLoadingView()
      }
    }
    .onChange(of: model.homeVisit, initial: true) { _, newVisit in
      guard newVisit != visit else { return }
      visit = newVisit
      conversation = model.minter.id()
    }
  }
}
