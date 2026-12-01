import HarmonyClient
import HarmonyCore
import SwiftUI

/// "N running scripts" over a Work conversation's composer while any of its
/// scripts runs in the background; opens ``BackgroundScriptsSheet``
/// (docs/DATA.md, Background jobs).
struct RunningScriptsLink: View {
  let conversation: String
  /// The conversation's messages, whose tool calls give each script its
  /// description.
  let messages: [ChatMessage]
  @Environment(AppModel.self) private var app
  @State private var jobs: [TunnelCallRecord] = []
  @State private var failure: String?
  @State private var isShowingSheet = false

  private var running: [TunnelCallRecord] { jobs.filter(\.isActive) }

  var body: some View {
    Group {
      if !running.isEmpty {
        Button { isShowingSheet = true } label: {
          Text(running.count == 1 ? "1 running script" : "\(running.count) running scripts")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.tint)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the scripts running in the background")
      }
    }
    .task(id: conversation) { await follow() }
    .sheet(isPresented: $isShowingSheet) {
      BackgroundScriptsSheet(jobs: jobs, purposes: ScriptPurposes(messages: messages), failure: failure)
    }
  }

  private func follow() async {
    do {
      for try await snapshot in app.connection.tunnelJobs(conversation) {
        jobs = snapshot.value
        failure = nil
      }
    } catch is CancellationError {
      return  // The screen closed.
    } catch {
      failure = "The scripts stopped updating: \(error.localizedDescription)"
    }
  }
}
