import HarmonyCore
import SwiftUI

/// One background script: its description, script and output, the output
/// streaming live while it runs (docs/DATA.md, Background jobs).
struct BackgroundScriptDetailView: View {
  let job: TunnelCallRecord
  let purpose: String?

  var body: some View {
    List {
      if let purpose { ToolCallSection(title: "Description", text: purpose) }
      if let script = job.input.script { ToolCallSection(title: "Script", text: script) }
      LiveScriptOutputSection(call: job.call, initial: job)
    }
    .navigationTitle("Run Script")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}
