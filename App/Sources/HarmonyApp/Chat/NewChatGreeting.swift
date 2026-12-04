import SwiftUI

/// The ordinary new-chat greeting: a small day-of-week welcome centered in
/// the space the composer leaves, in the quiet two-line hierarchy of modern
/// assistant apps.
struct NewChatGreeting: View {
  var body: some View {
    VStack(spacing: 5) {
      Text("\(weekdayGreeting) 🎉")
        .font(.system(size: 21, weight: .medium))
      Text("What's on your mind today?")
        .font(.system(size: 19))
        .foregroundStyle(.secondary)
    }
    .multilineTextAlignment(.center)
    .padding(.horizontal, 28)
    .transition(.opacity.combined(with: .scale(scale: 0.985)))
  }

  private var weekdayGreeting: String {
    let weekday = Calendar.current.component(.weekday, from: Date())
    let names = [
      1: "Sunday",
      2: "Monday",
      3: "Tuesday",
      4: "Wednesday",
      5: "Thursday",
      6: "Friday",
      7: "Saturday",
    ]
    return "Happy \(names[weekday] ?? "day")"
  }
}
