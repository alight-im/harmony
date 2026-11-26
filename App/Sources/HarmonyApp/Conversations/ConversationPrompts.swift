import HarmonyClient
import HarmonyCore
import SwiftUI

/// Presents what ``ConversationMenuItems`` asks for: the rename alert, the
/// move-to-project sheet and the delete confirmation, then performs it.
struct ConversationPrompts: ViewModifier {
  var conversation: ConversationRecord
  @Binding var prompt: ConversationPrompt?
  /// Called after the conversation is deleted.
  var onDelete: () -> Void = {}
  @Environment(AppModel.self) private var app
  @State private var title = ""

  func body(content: Content) -> some View {
    content
      .alert("Rename Chat", isPresented: isPresented(.rename)) {
        TextField("Chat title", text: $title)
        Button("Cancel", role: .cancel) {}
        Button("Save") {
          let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
          guard !trimmed.isEmpty else { return }
          Task { await app.list.rename(conversation, to: trimmed) }
        }
      } message: {
        Text("Enter a new name for this conversation.")
      }
      .sheet(isPresented: isPresented(.move)) {
        MoveConversationSheet(
          projects: app.list.projects,
          current: conversation.project,
          onMove: { project in Task { await app.list.move(conversation, to: project) } }
        )
      }
      .modifier(
        ConfirmChatDelete(isPresented: isPresented(.delete), title: conversation.title) {
          onDelete()
          Task { await app.list.delete(conversation) }
        }
      )
      .onChange(of: prompt) { _, prompt in
        if prompt == .rename { title = conversation.title }
      }
  }

  private func isPresented(_ kind: ConversationPrompt) -> Binding<Bool> {
    Binding(
      get: { prompt == kind },
      set: { if !$0, prompt == kind { prompt = nil } }
    )
  }
}

extension View {
  /// Presents the prompts of a conversation's ``ConversationMenuItems``.
  func conversationPrompts(
    for conversation: ConversationRecord,
    prompt: Binding<ConversationPrompt?>,
    onDelete: @escaping () -> Void = {}
  ) -> some View {
    modifier(ConversationPrompts(conversation: conversation, prompt: prompt, onDelete: onDelete))
  }
}
