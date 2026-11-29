import HarmonyCore
import HarmonyClient
import SwiftUI

/// A person's initials in a circle, as Contacts draws someone without a
/// photo: white letters on a soft gray gradient, sized to the circle.
struct AccountAvatar: View {
  let name: String
  var size: CGFloat = 40

  var body: some View {
    ZStack {
      Circle().fill(
        LinearGradient(
          colors: [Color(white: 0.64), Color(white: 0.46)], startPoint: .top, endPoint: .bottom))
      Text(initials)
        .font(.system(size: size * 0.42, weight: .medium, design: .rounded))
        .foregroundStyle(.white)
        .minimumScaleFactor(0.5)
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }

  /// The first letters of the first two words of the name; for a name that
  /// is an email address, the first letter before the `@`.
  private var initials: String {
    let name = name.split(separator: "@").first.map(String.init) ?? name
    let words = name.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "_" || $0 == "-" })
    let letters = name.contains(" ") ? words.prefix(2).compactMap(\.first) : words.prefix(1).compactMap(\.first)
    return String(letters).uppercased()
  }
}
