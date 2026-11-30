import AlightUI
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
  /// Scripts doing work; one waiting on sub-agents is listed under Waiting.
  private var runningJobs: [TunnelCallRecord] { jobs.filter { $0.isActive && !isWaiting($0) } }
  private var waitingJobs: [TunnelCallRecord] { jobs.filter { $0.isActive && isWaiting($0) } }
  private var finishedJobs: [TunnelCallRecord] { jobs.filter { !$0.isActive } }
  private var runningCalls: [MessagePart] { toolCalls.filter { $0.state == .running && !TaskCounts.isWait($0) } }
  /// `wait_script` calls still waiting on their job.
  private var waitingCalls: [MessagePart] { toolCalls.filter { $0.state == .running && TaskCounts.isWait($0) } }

  private func isWaiting(_ job: TunnelCallRecord) -> Bool {
    TaskCounts.waitsOnAgents(job) && !runningAgents.isEmpty
  }
  /// Finished tool calls, newest first.
  /// Events in a reply are not tool calls (docs/DATA.md, Conversation events).
  private var finishedCalls: [MessagePart] { toolCalls.filter { $0.state != .running && $0.event == nil }.reversed() }

  var body: some View {
    NavigationStack {
      // The shared sheet list, as every sheet in Harmony: grouped rows on
      // the system sheet's own page, never a custom material.
      SheetList {
        Section("Running") {
          if runningAgents.isEmpty && runningJobs.isEmpty && runningCalls.isEmpty {
            Text("Nothing is running.").foregroundStyle(.secondary)
          }
          ForEach(runningAgents) { agentRow($0) }
          ForEach(runningJobs) { jobRow($0) }
          ForEach(runningCalls) { callRow($0) }
        }
        // What only waits on a running task: a `wait_script`, a script
        // waiting on sub-agents (docs/DATA.md, Tasks).
        if !waitingJobs.isEmpty || !waitingCalls.isEmpty {
          Section("Waiting") {
            ForEach(waitingJobs) { jobRow($0) }
            ForEach(waitingCalls) { callRow($0) }
          }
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
      // A half sheet over the conversation that pulls up to full height.
      .presentationDetents([.medium, .large])
      .presentationDragIndicator(.visible)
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
          case .running where TaskCounts.isWait(call): Image(systemName: "hourglass").foregroundStyle(.secondary)
          case .running: ProgressView().controlSize(.small)
          case .completed: Image(systemName: "checkmark.circle").foregroundStyle(.secondary)
          case .failed: Image(systemName: "xmark.circle").foregroundStyle(.secondary)
          }
        }
        .frame(width: 22)
        Text(title(of: call))
          .lineLimit(2)
      }
    }
  }

  /// A call's description; a running wait says what it waits for.
  private func title(of call: MessagePart) -> String {
    guard call.state == .running, let waited = TaskCounts.waitedJob(of: call) else {
      return call.purpose ?? call.toolLabel
    }
    let job = jobs.first { $0.call.hasPrefix(waited.lowercased()) }
    return "Waiting for " + (job.map { purposes.title(of: $0) } ?? "job \(waited)")
  }

  private func jobRow(_ job: TunnelCallRecord) -> some View {
    NavigationLink {
      BackgroundScriptDetailView(job: job, purpose: purposes.purpose(of: job))
    } label: {
      BackgroundScriptRow(job: job, title: purposes.title(of: job))
    }
  }
}
