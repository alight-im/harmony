import AlightUIOutsiderUI
import SwiftUI

/// One large More-grid card: its name in the top-left and a single colored
/// symbol resting toward the lower-left, with a springy press response.
struct MoreCard: View {
  let title: String
  let systemImage: String
  let color: Color
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 0) {
        Text(title)
          .font(.title3)
          .foregroundStyle(.primary)
          .lineLimit(1)
        Spacer(minLength: 0)
        Image(systemName: systemImage)
          .font(.system(size: 30, weight: .regular))
          .foregroundStyle(color)
          .frame(width: 42, height: 42, alignment: .leading)
      }
      .padding(.horizontal, 18)
      .padding(.top, 15)
      .padding(.bottom, 12)
      .frame(maxWidth: .infinity)
      .frame(height: 116)
      .contentShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
    }
    .buttonStyle(MoreCardButtonStyle())
    .alightSurface(.raised, in: RoundedRectangle(cornerRadius: 25, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: 25, style: .continuous)
        .strokeBorder(.white.opacity(0.34), lineWidth: 0.6)
    }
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
