import HarmonyCore
import HarmonyUI
import SwiftUI

/// The card an edit tool call leaves in the reply: the file it changed, how
/// many lines, and a sheet with the whole diff.
struct EditToolCallView: View {
  var call: MessagePart
  @State private var presented = false

  var body: some View {
    if let diff = EditDiff.parse(toolName: call.tool, input: call.input) {
      Button {
        presented = true
      } label: {
        HStack(spacing: 10) {
          Image(systemName: "doc.text")
            .foregroundStyle(.secondary)
          VStack(alignment: .leading, spacing: 3) {
            Text(diff.files.first?.path ?? "File changes")
              .font(.system(.subheadline, design: .monospaced))
              .lineLimit(1)
              .truncationMode(.middle)
            Text(status(diff))
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          Spacer(minLength: 4)
          Text("+\(diff.additions)").foregroundStyle(.green)
          Text("−\(diff.deletions)").foregroundStyle(.red)
          Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .font(.caption.weight(.semibold))
        .padding(12)
        .background(Color.harmonySurface, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .sheet(isPresented: $presented) {
        NavigationStack {
          ToolCallDetailView(call: call)
            .toolbar {
              ToolbarItem(placement: .cancellationAction) {
                Button("Done") { presented = false }
              }
            }
        }
      }
    }
  }

  private func status(_ diff: EditDiff) -> String {
    let files = diff.files.count > 1 ? "\(diff.files.count) files · " : ""
    switch call.state {
    case .running: return files + "Applying changes"
    case .failed: return files + "Changes failed"
    case .completed: return files + "View changes"
    }
  }
}
