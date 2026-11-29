import HarmonyClient
import HarmonyCore
import SwiftUI

/// "N running tasks" over a Work conversation's composer while any of its
/// scripts runs in the background or any of its sub-agents works; opens
/// ``BackgroundTasksSheet`` (docs/DATA.md, Background jobs, Sub-agents).
struct RunningTasksLink: View {
  let conversation: String
  /// The conversation's messages, whose tool calls give each script its
  /// description.
  let messages: [ChatMessage]
  @Environment(AppModel.self) private var app
  @State private var jobs: [TunnelCallRecord] = []
  @State private var agents: [ConversationRecord] = []
  @State private var failure: String?
  @State private var isShowingSheet = false

  private var runningCount: Int {
    jobs.filter(\.isActive).count + agents.filter { $0.runState != .idle }.count
  }

  var body: some View {
    Group {
      if runningCount > 0 || isShowingSheet {
        // A glass pill over the composer, as the app's other floating
        // controls; it opens the half sheet.
        Button { isShowingSheet = true } label: {
          HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(runningCount == 1 ? "1 running task" : "\(runningCount) running tasks")
              .font(.subheadline.weight(.medium))
              .contentTransition(.numericText())
            Image(systemName: "chevron.up").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
          }
          .padding(.horizontal, 4)
        }
        .buttonStyle(.glass)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy, value: runningCount)
        .accessibilityHint("Shows the scripts and sub-agents running in the background")
      }
    }
    .task(id: conversation) { await followJobs() }
    .task(id: conversation) { await followAgents() }
    .sheet(isPresented: $isShowingSheet) {
      BackgroundTasksSheet(
        jobs: jobs, agents: agents, purposes: ScriptPurposes(messages: messages), failure: failure)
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
