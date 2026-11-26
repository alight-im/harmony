import SwiftUI

/// A failed load: a warning glyph, the message and an optional Retry button.
/// Ported from pre-KLF `Components/ErrorStateView.swift`.
struct ErrorStateView: View {
  var message: String
  var retry: (() -> Void)?

  var body: some View {
    VStack(spacing: 12) {
      Image(systemName: "exclamationmark.triangle")
        .foregroundStyle(.orange)
        .font(.title)
      Text(message)
        .multilineTextAlignment(.center)
        .foregroundStyle(.secondary)
      if let retry {
        Button("Retry", action: retry)
          .buttonStyle(.borderedProminent)
      }
    }
    .padding()
  }
}
