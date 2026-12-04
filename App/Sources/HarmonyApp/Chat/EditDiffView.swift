import AlightUIOutsiderUI
import SwiftUI

/// A unified Git-style view of one tool call's edit instructions. It sits in
/// a list section, which is its card, so it paints no box of its own.
struct EditDiffView: View {
  var diff: EditDiff

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      ForEach(Array(diff.files.enumerated()), id: \.offset) { _, file in
        VStack(alignment: .leading, spacing: 0) {
          VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
              Text(file.path)
                .font(.system(.subheadline, design: .monospaced).weight(.medium))
                .textSelection(.enabled)
              Spacer(minLength: 0)
              counts(file)
            }
            if let destination = file.destination {
              Label(destination, systemImage: "arrow.turn.down.right")
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
            }
            Text(file.operation)
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          .padding(12)

          if !file.lines.isEmpty {
            Divider()
            ScrollView(.horizontal, showsIndicators: true) {
              VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(file.lines.enumerated()), id: \.offset) { _, line in
                  HStack(alignment: .top, spacing: 8) {
                    Text(marker(line.kind))
                      .foregroundStyle(tint(line.kind))
                      .frame(width: 14)
                      .accessibilityHidden(true)
                    Text(line.text.isEmpty ? " " : line.text)
                      .foregroundStyle(line.kind == .hunk ? Color.secondary : Color.primary)
                      .textSelection(.enabled)
                      .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 12)
                  }
                  .font(.system(size: 12, design: .monospaced))
                  .padding(.horizontal, 10)
                  .padding(.vertical, 3)
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .alightSurface(.tinted(tint(line.kind).opacity(line.kind == .context ? 0 : 0.12)))
                  .accessibilityElement(children: .combine)
                  .accessibilityLabel("\(spokenKind(line.kind)) \(line.text)")
                }
              }
              .fixedSize(horizontal: true, vertical: false)
            }
          }
        }
      }
    }
  }

  private func counts(_ file: EditDiff.File) -> some View {
    HStack(spacing: 6) {
      Text("+\(file.additions)").foregroundStyle(.green)
      Text("−\(file.deletions)").foregroundStyle(.red)
    }
    .font(.system(.caption, design: .monospaced).weight(.semibold))
    .fixedSize()
    .accessibilityLabel("\(file.additions) added lines, \(file.deletions) removed lines in these instructions")
  }

  private func marker(_ kind: EditDiff.Line.Kind) -> String {
    switch kind {
    case .addition: "+"
    case .deletion: "−"
    case .context, .hunk: " "
    }
  }

  private func tint(_ kind: EditDiff.Line.Kind) -> Color {
    switch kind {
    case .addition: .green
    case .deletion: .red
    case .hunk: .blue
    case .context: .clear
    }
  }

  private func spokenKind(_ kind: EditDiff.Line.Kind) -> String {
    switch kind {
    case .addition: "Added"
    case .deletion: "Removed"
    case .context: "Context"
    case .hunk: "Section"
    }
  }
}
