import SwiftUI

/// A round clear-glass button with one SF Symbol.
struct IconButton: View {
  var systemImage: String
  var accessibilityLabel: String
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: systemImage)
        .font(.headline)
        .frame(width: Constants.minimumTapTarget, height: Constants.minimumTapTarget)
    }
    .buttonStyle(.plain)
    .glassEffect(.clear.interactive(), in: Circle())
    .accessibilityLabel(accessibilityLabel)
  }
}
