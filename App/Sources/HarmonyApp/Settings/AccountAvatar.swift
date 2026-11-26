import SwiftUI

/// A circle with a person's initials, as the account rows show.
struct AccountAvatar: View {
  let name: String
  var size: CGFloat = 40

  var body: some View {
    ZStack {
      Circle().fill(Color.accentColor.opacity(0.18))
      Text(initials)
        .font(.caption.bold())
        .foregroundStyle(Color.accentColor)
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }

  private var initials: String {
    name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
  }
}
