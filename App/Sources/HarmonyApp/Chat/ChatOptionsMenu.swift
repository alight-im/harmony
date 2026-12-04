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
  /// The conversation's messages when it is Work, which offers Background
  /// Tasks: its ``TasksSheet`` at any time, not only while one runs.
  var tasks: [ChatMessage]? = nil
  @Environment(AppModel.self) private var app
  @State private var prompt: ConversationPrompt?
  @State private var isShowingTasks = false

  var body: some View {
    Menu {
      if Platform.isTouchDevice {
        Button("New chat", systemImage: "square.and.pencil") { app.startNewConversation() }
      }
      Section(conversation.title) {
        ConversationMenuItems(conversation: conversation, prompt: $prompt)
      }
      if tasks != nil {
        Section {
          Button("Background Tasks", systemImage: "square.stack.3d.up") { isShowingTasks = true }
        }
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
      Label("Chat options", systemImage: "ellipsis").reportsToolbarButtonRow()
    }
    .conversationPrompts(for: conversation, prompt: $prompt) {
      app.startNewConversation()
    }
    .sheet(isPresented: $isShowingTasks) {
      ConversationTasksSheet(conversation: conversation.conversation, messages: tasks ?? [])
    }
  }
}

/// ``TasksSheet`` for one conversation, following its background scripts
/// and sub-agents live while it shows (docs/DATA.md, Tasks).
struct ConversationTasksSheet: View {
  let conversation: String
  let messages: [ChatMessage]
  @Environment(AppModel.self) private var app
  @State private var jobs: [TunnelCallRecord] = []
  @State private var agents: [ConversationRecord] = []
  @State private var failure: String?

  var body: some View {
    TasksSheet(
      jobs: jobs, agents: agents, toolCalls: RunningTasksLink.toolCalls(in: messages, less: jobs),
      purposes: ScriptPurposes(messages: messages), failure: failure)
      .task(id: conversation) {
        do {
          for try await snapshot in app.connection.tunnelJobs(conversation) { jobs = snapshot.value }
        } catch is CancellationError {
          return  // The sheet closed.
        } catch {
          failure = "The scripts stopped updating: \(error.localizedDescription)"
        }
      }
      .task(id: conversation) {
        do {
          for try await snapshot in app.connection.subagents(conversation) { agents = snapshot.value }
        } catch is CancellationError {
          return  // The sheet closed.
        } catch {
          failure = "The sub-agents stopped updating: \(error.localizedDescription)"
        }
      }
  }
}
