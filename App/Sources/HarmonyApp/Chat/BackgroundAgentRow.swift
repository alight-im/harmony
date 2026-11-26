import HarmonyClient
import HarmonyCore
import SwiftUI

/// One sub-agent: its name, "Agent" with how long its reply has run or how
/// it stands, and while it works a stop button (docs/DATA.md, Sub-agents).
struct BackgroundAgentRow: View {
  let agent: ConversationRecord
  @Environment(AppModel.self) private var app
  @State private var stopFailure: String?

  private var isWorking: Bool { agent.runState != .idle }

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: "person.crop.circle.badge.checkmark")
        .foregroundStyle(.secondary)
        .frame(width: 24)
      VStack(alignment: .leading, spacing: 2) {
        Text(agent.title)
          .lineLimit(2)
        TimelineView(.periodic(from: .now, by: 1)) { context in
          Text("Agent  \(status(at: context.date))")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
        if let stopFailure {
          Text(stopFailure).font(.footnote).foregroundStyle(.red)
        }
      }
      Spacer(minLength: 0)
      if isWorking {
        Button("Stop", systemImage: "stop.circle") { stop() }
          .labelStyle(.iconOnly)
          .font(.title2)
          .buttonStyle(.borderless)
      }
    }
  }

  private func status(at date: Date) -> String {
    if isWorking {
      return BackgroundScriptRow.duration(Int64(date.timeIntervalSince1970 * 1000) - agent.updated)
    }
    return agent.failure == nil ? "Completed" : "Failed"
  }

  private func stop() {
    let request = StopReply(
      command: UUID().uuidString.lowercased(), conversation: agent.conversation,
      at: Int64(Date().timeIntervalSince1970 * 1000))
    let connection = app.connection
    Task {
      do {
        _ = try await connection.stop(request)
        stopFailure = nil
      } catch {
        stopFailure = "Stopping failed: \(error.localizedDescription)"
      }
    }
  }
}
