import SwiftUI

/// A centered icon, title and message for a page with nothing to show.
struct EmptyStateView: View {
  var systemImage: String
  var title: String
  var message: String

  var body: some View {
    VStack(spacing: 14) {
      Image(systemName: systemImage)
        .font(.system(size: 38, weight: .semibold))
        .foregroundStyle(.secondary)
      Text(title)
        .font(.title3.bold())
      Text(message)
        .font(.body)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 320)
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
