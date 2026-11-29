import HarmonyUI
import HarmonyClient
import HarmonyCore
import SwiftUI

/// A Work conversation's background tasks: its working sub-agents and
/// running scripts over the finished ones (docs/DATA.md, Background jobs,
/// Sub-agents). A sub-agent opens as its conversation, history and composer;
/// a script as its script with its output streaming.
struct BackgroundTasksSheet: View {
  let jobs: [TunnelCallRecord]
  let agents: [ConversationRecord]
  let purposes: ScriptPurposes
  let failure: String?
  @Environment(\.dismiss) private var dismiss
  @State private var isShowingFinished = true

  private var runningAgents: [ConversationRecord] { agents.filter { $0.runState != .idle } }
  private var idleAgents: [ConversationRecord] { agents.filter { $0.runState == .idle } }
  private var runningJobs: [TunnelCallRecord] { jobs.filter(\.isActive) }
  private var finishedJobs: [TunnelCallRecord] { jobs.filter { !$0.isActive } }

  var body: some View {
    NavigationStack {
      List {
        Section("Running") {
          if runningAgents.isEmpty && runningJobs.isEmpty {
            Text("Nothing is running.").foregroundStyle(.secondary)
          }
          ForEach(runningAgents) { agentRow($0) }
          ForEach(runningJobs) { jobRow($0) }
        }
        let finishedCount = idleAgents.count + finishedJobs.count
        if finishedCount > 0 {
          Section(isExpanded: $isShowingFinished) {
            ForEach(idleAgents) { agentRow($0) }
            ForEach(finishedJobs) { jobRow($0) }
          } header: {
            Text("Finished \(finishedCount)")
          }
        }
      }
      .scrollContentBackground(.hidden)
      .navigationTitle("Background tasks")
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

  private func jobRow(_ job: TunnelCallRecord) -> some View {
    NavigationLink {
      BackgroundScriptDetailView(job: job, purpose: purposes.purpose(of: job))
    } label: {
      BackgroundScriptRow(job: job, title: purposes.title(of: job))
    }
  }
}
