import AlightUIOutsiderUI
import SwiftUI

/// A shortcut on the More grid.
struct MoreCard: View {
  static let cornerRadius: CGFloat = 25
  static let height: CGFloat = 116
  static let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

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
      .frame(height: Self.height)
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
