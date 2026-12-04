import AlightUIOutsiderUI
import SwiftUI

/// A compact avatar that remains above the transcript as it scrolls underneath.
struct Portrait: View {
  let name: String
  let open: () -> Void

  var body: some View {
    Button(action: open) {
      VStack(spacing: -2) {
        Face().frame(width: 52, height: 52).zIndex(1)
        Text(name).font(.headline)
          .lineLimit(1).truncationMode(.tail)
          .padding(.horizontal, 14).frame(minHeight: 38)
          .alightSurface(.glass(interactive: true), in: Capsule())
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Tasks for \(name)")
  }
}
