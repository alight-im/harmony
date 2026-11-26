import HarmonyClient
import HarmonyCore
import SwiftUI

/// A script call's output, following the call so the output streams while
/// it runs (docs/DATA.md, Background jobs). Found by its call id, or by its
/// job name (the start of the id) when only that is known.
struct LiveScriptOutputSection: View {
  private let call: String?
  private let job: String?
  @State private var record: TunnelCallRecord?
  @State private var failure: String?
  @Environment(AppModel.self) private var app

  init(call: String, initial: TunnelCallRecord? = nil) {
    self.call = call
    job = nil
    _record = State(initialValue: initial)
  }

  init(job: String) {
    call = nil
    self.job = job
  }

  var body: some View {
    Group {
      if let failure {
        ToolCallSection(title: "Output", text: failure, isError: true)
      } else if let record {
        ToolCallSection(title: title(of: record), text: text(of: record))
      } else {
        ToolCallSection(title: "Output", text: "Loading…")
      }
    }
    .task(id: call ?? job) { await follow() }
  }

  private func title(of record: TunnelCallRecord) -> String {
    switch record.state {
    case .queued: "Output · waiting for the computer"
    case .running: "Output · live"
    case .done: "Output"
    case .cancelled: "Output · stopped"
    }
  }

  private func text(of record: TunnelCallRecord) -> String {
    guard let output = record.output, !output.isEmpty else {
      return record.isActive ? "Nothing printed yet." : "No output."
    }
    return output
  }

  private func follow() async {
    do {
      if let call {
        for try await snapshot in app.connection.tunnelCall(call) {
          update(snapshot.value, isSynced: snapshot.isSynced)
        }
      } else if let job {
        for try await snapshot in app.connection.tunnelJob(job) {
          update(snapshot.value, isSynced: snapshot.isSynced)
        }
      }
      if record == nil && failure == nil { failure = "This output is unavailable." }
    } catch is CancellationError {
      return  // The page closed.
    } catch {
      failure = "The output stopped updating: \(error.localizedDescription)"
    }
  }

  private func update(_ value: TunnelCallRecord?, isSynced: Bool) {
    if let value {
      record = value
      failure = nil
    } else if isSynced && record == nil {
      failure = "No output is available for this job."
    }
  }
}
