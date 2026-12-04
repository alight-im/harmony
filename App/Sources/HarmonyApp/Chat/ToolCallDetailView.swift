import Foundation
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// One tool call in full: what it does, each argument, and its output or
/// error, each in a box that copies, and Markdown that renders on request.
struct ToolCallDetailView: View {
  var call: MessagePart

  var body: some View {
    SheetList {
      Group {
        if let diff = EditDiff.parse(toolName: call.tool, input: call.input) {
          Section("Requested changes") {
            EditDiffView(diff: diff)
          }
        }
        ForEach(Array(inputs.enumerated()), id: \.offset) { _, field in
          ToolCallSection(title: field.title, text: field.value)
        }
        if let error = call.error, !error.isEmpty {
          ToolCallSection(title: "Error", text: error, isError: true)
        } else if let job = Self.backgroundJob(call) {
          // The script went on in the background: its output streams here.
          LiveScriptOutputSection(job: job)
        } else if let output = call.output, !output.isEmpty {
          let sources = WebSource.parse(output)
          if sources.isEmpty {
            ToolCallSection(title: "Output", text: output)
          } else {
            ToolCallSection(title: "Output", text: output) { WebSourceList(sources: sources) }
          }
        }
      }
    }
    .transaction { $0.animation = nil }
    .navigationTitle(call.toolLabel)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }

  /// The description first, then one section per argument; calls stored
  /// before arguments were kept show their input whole. A tool whose own
  /// argument is its description (a search's objective) shows only that.
  private var inputs: [(title: String, value: String)] {
    let fields = (call.fields ?? []).filter { !Self.hidden(call.tool).contains($0.name) }
    let ownPurpose = fields.contains { $0.value == call.purpose } || !Self.hidden(call.tool).isEmpty
    let purpose = ownPurpose ? [] : call.purpose.map { [("Description", $0)] } ?? []
    if call.fields != nil {
      return purpose + fields.map { (Self.title(of: $0.name), $0.value) }
    }
    return purpose + (call.input.isEmpty ? [] : [("Input", call.input)])
  }

  /// Arguments the server stopped keeping for a tool, still in calls saved
  /// before: a search's `mode`.
  /// The background job a script tool call became, from its answer
  /// ("… in the background as job `1a2b3c4d`."); nil for any other call
  /// (docs/DATA.md, Background jobs).
  static func backgroundJob(_ call: MessagePart) -> String? {
    // A monitor is a background job from the start (docs/DATA.md, Monitor scripts).
    let marker: Range<String.Index>?
    switch TunnelTool(rawValue: call.tool) {
    case .runScript, .patchAndRunScript: marker = call.output?.range(of: "in the background as job `")
    case .runMonitorScript, .patchAndRunMonitorScript: marker = call.output?.range(of: "Monitor started as job `")
    default: marker = nil
    }
    guard let output = call.output, let marker else { return nil }
    let job = output[marker.upperBound...].prefix { $0 != "`" }
    return job.isEmpty ? nil : String(job)
  }

  private static func hidden(_ tool: String) -> Set<String> {
    tool == "web_search" ? ["mode"] : []
  }

  /// `search_queries` reads "Search queries".
  private static func title(of name: String) -> String {
    let words = name.replacingOccurrences(of: "_", with: " ")
    return words.prefix(1).uppercased() + words.dropFirst()
  }
}
