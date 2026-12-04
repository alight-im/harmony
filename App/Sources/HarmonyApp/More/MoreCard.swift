import AlightUIOutsiderUI
import SwiftUI

/// A More shortcut is also the source of its return transition.
struct MoreCard: View {
  let title: String
  let systemImage: String
  let color: Color
  var icon: PluginIcon?
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        if let icon {
          PluginIconView(icon: icon, size: 30)
        } else {
          Image(systemName: systemImage)
          .font(.title3.weight(.medium))
          .foregroundStyle(color)
          .frame(width: 26)
        }
        Text(title)
          .font(.headline)
          .foregroundStyle(.primary)
          .lineLimit(1)
          .minimumScaleFactor(0.82)
      }
      .padding(.horizontal, 12)
      .frame(maxWidth: .infinity, minHeight: 60)
      .contentShape(Capsule())
    }
    .buttonStyle(MoreCardButtonStyle())
    .alightSurface(.glass, in: Capsule())
    .accessibilityLabel(title)
  }
}

/// Press feedback for a More card: a quick settle inward, without intercepting
/// the grid's vertical scrolling the way a drag gesture would.
private struct MoreCardButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.965 : 1)
      .opacity(configuration.isPressed ? 0.86 : 1)
      .animation(.spring(response: 0.22, dampingFraction: 0.68), value: configuration.isPressed)
  }
}
