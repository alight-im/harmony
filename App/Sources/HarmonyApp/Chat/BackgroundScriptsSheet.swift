import HarmonyClient
import HarmonyCore
import SwiftUI

/// A Work conversation's scripts: the running ones, each with how long it
/// has run and a stop button, over the finished ones (docs/DATA.md,
/// Background jobs).
struct BackgroundScriptsSheet: View {
  let jobs: [TunnelCallRecord]
  let purposes: ScriptPurposes
  let failure: String?
  @Environment(\.dismiss) private var dismiss
  @State private var isShowingFinished = true

  private var running: [TunnelCallRecord] { jobs.filter(\.isActive) }
  private var finished: [TunnelCallRecord] { jobs.filter { !$0.isActive } }

  var body: some View {
    NavigationStack {
      List {
        if let failure {
          Text(failure).foregroundStyle(.red)
        }
        Section("Running") {
          if running.isEmpty {
            Text("No script is running.").foregroundStyle(.secondary)
          }
          ForEach(running) { job in row(job) }
        }
        if !finished.isEmpty {
          Section(isExpanded: $isShowingFinished) {
            ForEach(finished) { job in row(job) }
          } header: {
            Text("Finished \(finished.count)")
          }
        }
      }
      .navigationTitle("Background scripts")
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
      .frame(minWidth: 480, minHeight: 420)
    #endif
  }

  private func row(_ job: TunnelCallRecord) -> some View {
    NavigationLink {
      BackgroundScriptDetailView(job: job, purpose: purposes.purpose(of: job))
    } label: {
      BackgroundScriptRow(job: job, title: purposes.title(of: job))
    }
  }
}
