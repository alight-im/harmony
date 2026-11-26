import SwiftUI

/// The skill mark: a cube in warm-to-cool colours.
struct SkillMark: View {
  let size: CGFloat

  var body: some View {
    Image(systemName: "cube.fill")
      .font(.system(size: size * 0.9, weight: .semibold))
      .foregroundStyle(
        LinearGradient(
          colors: [
            Color(red: 1, green: 0.72, blue: 0.2),
            Color(red: 0.95, green: 0.33, blue: 0.35),
            Color(red: 0.3, green: 0.5, blue: 0.95),
          ],
          startPoint: .top, endPoint: .bottom)
      )
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}
