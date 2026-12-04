import HarmonyClient
import HarmonyCore
import SwiftUI

/// One project in the Projects list: its title, its description when it has
/// one, and when it was last updated, each on its own line so the title gets
/// the row's full width.
struct ProjectRowView: View {
  var project: ProjectRecord

  var body: some View {
    Label {
      VStack(alignment: .leading, spacing: 2) {
        Text(project.title)
          .lineLimit(2)
        if let description = project.description, !description.isEmpty {
          Text(description)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .lineLimit(2)
        }
        Text("Updated \(DateFormattingService().relative(Date(milliseconds: project.updated)))")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    } icon: {
      Image(systemName: "folder")
        .foregroundStyle(.secondary)
        .overlay(alignment: .topLeading) {
          if project.pinned != nil {
            Image(systemName: "pin.fill")
              .font(.system(size: 9, weight: .semibold))
              .foregroundStyle(.primary)
              .offset(x: -6, y: -6)
              .accessibilityLabel("Pinned")
          }
        }
    }
  }
}
