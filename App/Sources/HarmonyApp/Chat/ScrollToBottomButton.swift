import SwiftUI

/// The round button that jumps back to the newest message: a Liquid Glass
/// circle that reacts to the touch.
struct ScrollToBottomButton: View {
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: "chevron.down")
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(.primary)
        .frame(width: 40, height: 40)
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .glassEffect(.regular.interactive(), in: Circle())
    .accessibilityLabel("Scroll to bottom")
  }
}
