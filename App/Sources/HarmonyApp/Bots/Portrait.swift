import AlightUIOutsiderUI
import SwiftUI

/// The Bot profile button in the shared conversation toolbar.
struct Portrait: View {
  let name: String
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      HStack(spacing: 7) {
        Face().frame(width: 30, height: 30)
        Text(name).font(.headline).lineLimit(1)
        Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
      }
      .frame(minHeight: AlightMetrics.minimumTapTarget)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Tasks for \(name)")
  }
}
