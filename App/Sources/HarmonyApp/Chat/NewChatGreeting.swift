import SwiftUI

/// The welcome in the new-chat space above the editor.
struct NewChatGreeting: View {
  var body: some View {
    VStack(spacing: 5) {
      TimelineView(.everyMinute) { context in
        Text(HarmonyGreeting.title(at: context.date))
          .font(.title2.weight(.medium))
          .accessibilityAddTraits(.isHeader)
      }
      Text("What's on your mind today?")
        .font(.body)
        .foregroundStyle(.secondary)
    }
    .multilineTextAlignment(.center)
    .padding(.horizontal, 28)
    .transition(.opacity.combined(with: .scale(scale: 0.985)))
  }
}
