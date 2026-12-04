import HarmonyClient
import HarmonyCore
import SwiftUI

/// "N running tasks" at the end of a conversation's transcript while any of its tool
/// calls runs, any of its scripts runs in the background or any of its
/// sub-agents works; opens ``TasksSheet`` (docs/DATA.md, Tasks).
struct RunningTasksLink: View {
  let conversation: String
  /// The conversation's messages, whose tool calls give each script its
  /// description.
  let messages: [ChatMessage]
  /// Room above the link while it shows: the reply's own spacing between
  /// its rows, since the link ends the reply.
  var spacingAbove: CGFloat = 0
  @Environment(AppModel.self) private var app
  @State private var jobs: [TunnelCallRecord] = []
  @State private var agents: [ConversationRecord] = []
  @State private var failure: String?
  @State private var isShowingSheet = false

  /// The conversation's tool calls, less the scripts listed as their
  /// background jobs.
  private var toolCalls: [MessagePart] { Self.toolCalls(in: messages, less: jobs) }

  /// `messages`' tool calls, less the scripts listed as `jobs`.
  static func toolCalls(in messages: [ChatMessage], less jobs: [TunnelCallRecord]) -> [MessagePart] {
    let jobScripts = Set(jobs.compactMap(\.input.script))
    return messages.flatMap(\.parts).filter { part in
      guard let script = part.fields?.first(where: { $0.name == "script" })?.value else { return true }
      return !jobScripts.contains(script)
    }
  }

  /// What runs and what only waits on it (docs/DATA.md, Tasks).
  private var counts: TaskCounts { TaskCounts(jobs: jobs, agents: agents, toolCalls: toolCalls) }

  var body: some View {
    Group {
      if !counts.isEmpty || isShowingSheet {
        Button { isShowingSheet = true } label: {
          Text(counts.text)
            .font(.subheadline.weight(.medium))
            // Blue, as a link: Harmony's own tint is neutral grey.
            .foregroundStyle(.primary)
            .contentTransition(.numericText())
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .padding(.top, spacingAbove)
        .animation(.snappy, value: counts)
        .accessibilityHint("Shows the conversation's tasks: tool calls, scripts and sub-agents")
        // Fades in as the first task starts and out after the last ends,
        // never popping.
        .transition(.opacity)
      }
    }
    .animation(.easeInOut(duration: 0.3), value: !counts.isEmpty || isShowingSheet)
    .task(id: conversation) { await followJobs() }
    .task(id: conversation) { await followAgents() }
    .sheet(isPresented: $isShowingSheet) {
      TasksSheet(
        jobs: jobs, agents: agents, toolCalls: toolCalls, purposes: ScriptPurposes(messages: messages),
        failure: failure)
    }
  }

  private func followJobs() async {
    do {
      for try await snapshot in app.connection.tunnelJobs(conversation) { jobs = snapshot.value }
    } catch is CancellationError {
      return  // The screen closed.
    } catch {
      failure = "The scripts stopped updating: \(error.localizedDescription)"
    }
  }

  private func followAgents() async {
    do {
      for try await snapshot in app.connection.subagents(conversation) { agents = snapshot.value }
    } catch is CancellationError {
      return  // The screen closed.
    } catch {
      failure = "The sub-agents stopped updating: \(error.localizedDescription)"
    }
  }
}
