import HarmonyClient
import HarmonyCore
import SwiftUI

/// Every action on one conversation, for a context menu or a toolbar menu:
/// a new chat, rename, regenerate the title, pin, move to a project, archive
/// and delete. Pin and archive act at once; the others set `prompt`, which
/// ``ConversationPrompts`` presents.
struct ConversationMenuItems: View {
  var conversation: ConversationRecord
  @Binding var prompt: ConversationPrompt?
  @Environment(AppModel.self) private var app

  var body: some View {
    Button("New Chat", systemImage: "square.and.pencil") { app.startNewConversation() }
    Divider()
    Button("Rename", systemImage: "pencil") { prompt = .rename }
    Button("Regenerate Title", systemImage: "sparkles") {
      Task { await app.list.regenerateTitle(conversation) }
    }
    Button(
      conversation.pinned == nil ? "Pin" : "Unpin",
      systemImage: conversation.pinned == nil ? "pin" : "pin.slash"
    ) {
      Task { await app.list.setPinned(conversation.pinned == nil, conversation) }
    }
    Button("Add to Project", systemImage: "folder.badge.plus") { prompt = .move }
    Divider()
    Button(
      conversation.archived == nil ? "Archive" : "Unarchive",
      systemImage: conversation.archived == nil ? "archivebox" : "archivebox.fill"
    ) {
      Task { await app.list.setArchived(conversation.archived == nil, conversation) }
    }
    Button("Delete", systemImage: "trash", role: .destructive) { prompt = .delete }
      .tint(.red)
  }
}
