import SwiftUI

/// A spinner with a caption, for a page that is still loading.
struct LoadingStateView: View {
  var title: String

  var body: some View {
    VStack(spacing: 14) {
      ProgressView()
      Text(title)
        .foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
