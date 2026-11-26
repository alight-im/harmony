import HarmonyClient
import HarmonyCore
import SwiftUI

/// One background script: its description, "Script" with how long it has
/// run or how it ended, and while it runs a stop button.
struct BackgroundScriptRow: View {
  let job: TunnelCallRecord
  let title: String
  @Environment(AppModel.self) private var app
  @State private var stopFailure: String?

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: "swift")
        .foregroundStyle(.secondary)
        .frame(width: 24)
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .lineLimit(2)
        TimelineView(.periodic(from: .now, by: 1)) { context in
          Text("Script  \(status(at: context.date))")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
        if let stopFailure {
          Text(stopFailure).font(.footnote).foregroundStyle(.red)
        }
      }
      Spacer(minLength: 0)
      if job.isActive {
        Button("Stop", systemImage: "stop.circle") { stop() }
          .labelStyle(.iconOnly)
          .font(.title2)
          .buttonStyle(.borderless)
      }
    }
  }

  private func status(at date: Date) -> String {
    switch job.state {
    case .queued: "Waiting for the computer"
    case .running: Self.duration(Int64(date.timeIntervalSince1970 * 1000) - job.created)
    case .done: "Completed"
    case .cancelled: "Stopped"
    }
  }

  /// "35s", or "2m 5s" past a minute.
  static func duration(_ milliseconds: Int64) -> String {
    let seconds = max(0, milliseconds / 1000)
    return seconds < 60 ? "\(seconds)s" : "\(seconds / 60)m \(seconds % 60)s"
  }

  private func stop() {
    let stop = TunnelJobStop(call: job.call, at: Int64(Date().timeIntervalSince1970 * 1000))
    let connection = app.connection
    Task {
      do {
        try await connection.stopTunnelJob(stop)
        stopFailure = nil
      } catch {
        stopFailure = "Stopping failed: \(error.localizedDescription)"
      }
    }
  }
}
