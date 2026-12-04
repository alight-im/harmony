import SwiftUI

/// The welcome in the new-chat space above the editor.
struct NewChatGreeting: View {
  var body: some View {
    VStack(spacing: 5) {
      TimelineView(.everyMinute) { context in
        let title = HarmonyGreeting.title(at: context.date)
        Text(title)
          .font(.title2.weight(.medium))
          .accessibilityAddTraits(.isHeader)
          .contentTransition(.opacity)
          .animation(.easeInOut(duration: 0.22), value: title)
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
