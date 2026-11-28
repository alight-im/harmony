import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// The Work page: every work conversation, newest first, with search and a
/// toolbar button that starts a new one. It is the Work tab's root on touch
/// devices; on the Mac it opens from the sidebar like the other pages.
struct WorkScreen: View {
  @Environment(AppModel.self) private var app
  @State private var searchText = ""
  @State private var presentedChat: PushedChat?

  var body: some View {
    NavigationStack {
      List {
        if sections.pinned.isEmpty {
          ForEach(filtered(sections.recent)) { row($0) }
        } else {
          Section("Pinned") {
            ForEach(filtered(sections.pinned)) { row($0) }
          }
          Section("Recent") {
            ForEach(filtered(sections.recent)) { row($0) }
          }
        }
      }
      .listStyle(.plain)
      .overlay { emptyState }
      .navigationTitle("Work")
      #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
      #endif
      .pageSidebarToolbar()
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Button {
            presentedChat = PushedChat(conversation: app.minter.id(), isNew: true)
          } label: {
            Label("New Work Chat", systemImage: "square.and.pencil")
          }
        }
      }
      .harmonyPageSearchable(text: $searchText, prompt: "Search work conversations")
      .navigationDestination(item: $presentedChat) { chat in
        PushedChatDestination(chat: chat)
      }
    }
  }

  /// Every work conversation — in a project or not — in pinned/recent/
  /// archived sections. Archived ones are not listed, as in the sidebar.
  private var sections: ConversationSections {
    ConversationSections(app.list.conversations.filter { $0.kind == .work })
  }

  private var workCount: Int {
    sections.pinned.count + sections.recent.count
  }

  @ViewBuilder
  private var emptyState: some View {
    if !app.list.isSynced && app.list.conversations.isEmpty {
      ProgressView("Loading conversations")
    } else if workCount == 0 && searchText.isEmpty {
      ContentUnavailableView(
        "No Work Conversations", systemImage: "hammer",
        description: Text("Work chats run in a folder on a computer and can use tools."))
    } else if filtered(sections.pinned).isEmpty && filtered(sections.recent).isEmpty {
      ContentUnavailableView.search(text: searchText)
    }
  }

  private func filtered(_ conversations: [ConversationRecord]) -> [ConversationRecord] {
    let query = SearchQuery(searchText)
    guard !query.isEmpty else { return conversations }
    return conversations.filter { query.matches($0.title) }
  }

  private func row(_ conversation: ConversationRecord) -> some View {
    ProjectConversationRow(conversation: conversation)
      .rowAction { presentedChat = PushedChat(conversation: conversation.conversation, project: conversation.project) }
  }
}

/// A conversation pushed onto a tab's navigation stack.
struct PushedChat: Hashable {
  var conversation: String
  /// The project a new conversation is made in, or nil.
  var project: String? = nil
  /// Whether the conversation was just minted for a new chat.
  var isNew = false
}

/// A conversation pushed onto a page's stack: the chat screen under a
/// transparent navigation bar that keeps only the back button.
private struct PushedChatDestination: View {
  var chat: PushedChat

  var body: some View {
    ChatScreen(conversation: chat.conversation, project: chat.project, isNew: chat.isNew)
      #if os(iOS)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
      #endif
  }
}
