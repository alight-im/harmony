import HarmonyUI
import HarmonyClient
import HarmonyCore
import SwiftUI

/// A conversation's tasks: every tool call, its background scripts and its
/// sub-agents, the running ones over the finished ones (docs/DATA.md,
/// Tasks). A sub-agent opens as its conversation, history and composer; a
/// script as its script with its output streaming; a tool call as its
/// input and result.
struct TasksSheet: View {
  let jobs: [TunnelCallRecord]
  let agents: [ConversationRecord]
  /// The conversation's tool calls, newest last; a script that also runs as
  /// a background job is listed once, as the job.
  let toolCalls: [MessagePart]
  let purposes: ScriptPurposes
  let failure: String?
  @Environment(\.dismiss) private var dismiss
  @State private var isShowingFinished = true

  private var runningAgents: [ConversationRecord] { agents.filter { $0.runState != .idle } }
  private var idleAgents: [ConversationRecord] { agents.filter { $0.runState == .idle } }
  private var runningJobs: [TunnelCallRecord] { jobs.filter(\.isActive) }
  private var finishedJobs: [TunnelCallRecord] { jobs.filter { !$0.isActive } }
  private var runningCalls: [MessagePart] { toolCalls.filter { $0.state == .running } }
  /// Finished tool calls, newest first.
  private var finishedCalls: [MessagePart] { toolCalls.filter { $0.state != .running }.reversed() }

  var body: some View {
    NavigationStack {
      List {
        Section("Running") {
          if runningAgents.isEmpty && runningJobs.isEmpty && runningCalls.isEmpty {
            Text("Nothing is running.").foregroundStyle(.secondary)
          }
          ForEach(runningAgents) { agentRow($0) }
          ForEach(runningJobs) { jobRow($0) }
          ForEach(runningCalls) { callRow($0) }
        }
        let finishedCount = idleAgents.count + finishedJobs.count + finishedCalls.count
        if finishedCount > 0 {
          Section(isExpanded: $isShowingFinished) {
            ForEach(idleAgents) { agentRow($0) }
            ForEach(finishedJobs) { jobRow($0) }
            ForEach(finishedCalls) { callRow($0) }
          } header: {
            Text("Finished \(finishedCount)")
          }
        }
      }
      .scrollContentBackground(.hidden)
      .navigationTitle("Tasks")
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
      }
    }
    #if os(macOS)
      .frame(minWidth: 520, minHeight: 520)
    #else
      // A blurred half sheet over the conversation that pulls up, as every
      // sheet in Harmony: the list draws no background of its own.
      .presentationDetents([.medium, .large])
      .presentationDragIndicator(.visible)
      .presentationBackground(.ultraThinMaterial)
    #endif
    .errorBanner(failure)
  }

  private func agentRow(_ agent: ConversationRecord) -> some View {
    NavigationLink {
      // The sub-agent's own conversation: history and composer, so the
      // person can write to it too.
      ChatScreen(conversation: agent.conversation)
        .navigationTitle(agent.title)
    } label: {
      BackgroundAgentRow(agent: agent)
    }
  }

  private func callRow(_ call: MessagePart) -> some View {
    NavigationLink {
      ToolCallDetailView(call: call)
    } label: {
      HStack(spacing: 12) {
        Group {
          switch call.state {
          case .running: ProgressView().controlSize(.small)
          case .completed: Image(systemName: "checkmark.circle").foregroundStyle(.secondary)
          case .failed: Image(systemName: "xmark.circle").foregroundStyle(.secondary)
          }
        }
        .frame(width: 22)
        Text(call.purpose ?? call.toolLabel)
          .lineLimit(2)
      }
    }
  }

  private func jobRow(_ job: TunnelCallRecord) -> some View {
    NavigationLink {
      BackgroundScriptDetailView(job: job, purpose: purposes.purpose(of: job))
    } label: {
      BackgroundScriptRow(job: job, title: purposes.title(of: job))
    }
  }
}
