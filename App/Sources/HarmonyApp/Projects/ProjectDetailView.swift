import HarmonyClient
import HarmonyCore
import SwiftUI

/// One project: its title and description, and its conversations, with
/// search and a toolbar button that starts a chat in it. A system `List`
/// under a large navigation title.
struct ProjectDetailView: View {
  var project: ProjectRecord
  @Environment(AppModel.self) private var app
  @State private var presentedChat: ProjectChat?
  @State private var searchText = ""

  var body: some View {
    List {
      if let description = project.description, !description.isEmpty {
        Section {
          Text(description)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .listRowSeparator(.hidden)
        }
      }
      Section {
        ForEach(filteredConversations) { conversation in
          Button {
            presentedChat = ProjectChat(conversation: conversation.conversation, project: project.project)
          } label: {
            ProjectConversationRow(conversation: conversation)
          }
          .tint(.primary)
          .warmsConversation(conversation.conversation)
          .onAppear {
            if searchText.isEmpty, conversation.id == filteredConversations.last?.id {
              app.list.loadMoreConversations()
            }
          }
        }
        if app.list.isLoadingMore {
          ProgressView()
            .frame(maxWidth: .infinity)
            .listRowSeparator(.hidden)
        }
      }
    }
    .listStyle(.plain)
    .warmConversationOrder(filteredConversations.map(\.conversation))
    .overlay { emptyState }
    .navigationTitle(project.title)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.large)
    #endif
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button {
          // A conversation that does not exist yet is the new-chat screen: it
          // becomes real with its first message.
          presentedChat = ProjectChat(conversation: app.minter.id(), project: project.project, isNew: true)
        } label: {
          Label("New Chat", systemImage: "square.and.pencil")
        }
      }
    }
    .harmonyPageSearchable(text: $searchText, prompt: "Search project chats")
    .navigationDestination(item: $presentedChat) { chat in
      ProjectChatDestination(chat: chat)
    }
  }

  @ViewBuilder
  private var emptyState: some View {
    if !app.list.isSynced && projectConversations.isEmpty {
      ProgressView("Loading conversations")
    } else if projectConversations.isEmpty {
      ContentUnavailableView(
        "No Conversations", systemImage: "bubble.left",
        description: Text("Start the first chat in this project."))
    } else if filteredConversations.isEmpty {
      ContentUnavailableView.search(text: searchText)
    }
  }

  private var filteredConversations: [ConversationRecord] {
    let query = SearchQuery(searchText)
    let conversations = projectConversations
    guard !query.isEmpty else { return conversations }
    return conversations.filter { query.matches($0.title) }
  }

  /// The project's conversations that are not archived, most recently updated first.
  private var projectConversations: [ConversationRecord] {
    let sections = app.list.sections(in: project.project)
    return (sections.pinned + sections.recent).sorted { $0.updated > $1.updated }
  }
}

/// A conversation pushed onto a project's stack: the chat screen under a
/// transparent navigation bar that keeps only the back button.
private struct ProjectChatDestination: View {
  var chat: ProjectChat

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
