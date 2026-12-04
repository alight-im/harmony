import AlightUIOutsiderUI
import SwiftUI

/// A More shortcut is also the source of its return transition.
struct MoreCard: View {
  static let shape = RoundedRectangle(cornerRadius: 25, style: .continuous)

  let title: String
  let systemImage: String
  let color: Color
  var icon: PluginIcon?
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 0) {
        Text(title)
          .font(.headline)
          .foregroundStyle(.primary)
          .lineLimit(1)
          .minimumScaleFactor(0.82)
        Spacer(minLength: 0)
        Group {
          if let icon {
            PluginIconView(icon: icon, size: 36)
          } else {
            Image(systemName: systemImage)
              .font(.system(size: 30, weight: .regular))
              .foregroundStyle(color)
          }
        }
        .frame(width: 42, height: 42, alignment: .leading)
      }
      .padding(.horizontal, 18)
      .padding(.top, 15)
      .padding(.bottom, 12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .frame(height: 116)
      .contentShape(Self.shape)
    }
    .buttonStyle(MoreCardButtonStyle())
    .alightSurface(.raised, in: Self.shape)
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
